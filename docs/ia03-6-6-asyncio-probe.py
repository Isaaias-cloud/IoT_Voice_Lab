"""Sonda aislada de sockets/event loop; no importa la aplicación IoT."""
import asyncio
import argparse
import json
import socket
import sys
import time


def result(name, func):
    started = time.perf_counter()
    try:
        detail = func()
        return {"test": name, "status": "PASS", "elapsed_ms": round((time.perf_counter() - started) * 1000, 1), "detail": detail}
    except Exception as exc:
        return {"test": name, "status": "ERROR", "elapsed_ms": round((time.perf_counter() - started) * 1000, 1), "detail": f"{type(exc).__name__}: {exc}"}


def test_asyncio_run():
    async def value():
        await asyncio.sleep(0)
        return "ok"

    return asyncio.run(value())


def test_loop_create_close():
    loop = asyncio.new_event_loop()
    try:
        return f"{type(loop).__name__}:created"
    finally:
        loop.close()


def test_socketpair():
    left, right = socket.socketpair()
    try:
        left.settimeout(2)
        right.settimeout(2)
        left.sendall(b"ping")
        received = right.recv(4)
        right.sendall(b"pong")
        echoed = left.recv(4)
        if received != b"ping" or echoed != b"pong":
            raise RuntimeError(f"unexpected data: {received!r}/{echoed!r}")
        return "ping/pong"
    finally:
        left.close()
        right.close()


def test_loopback_socket():
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(("127.0.0.1", 0))
    server.listen(1)
    server.settimeout(2)
    client = socket.create_connection(server.getsockname(), timeout=2)
    client.settimeout(2)
    peer, _ = server.accept()
    peer.settimeout(2)
    try:
        client.sendall(b"loop")
        received = peer.recv(4)
        peer.sendall(b"back")
        echoed = client.recv(4)
        if received != b"loop" or echoed != b"back":
            raise RuntimeError(f"unexpected data: {received!r}/{echoed!r}")
        return "127.0.0.1 loopback"
    finally:
        peer.close()
        client.close()
        server.close()


def test_asyncio_loopback():
    async def exchange():
        received = []

        async def handle(reader, writer):
            received.append(await asyncio.wait_for(reader.readexactly(4), timeout=2))
            writer.write(b"back")
            await writer.drain()
            writer.close()
            await writer.wait_closed()

        server = await asyncio.start_server(handle, "127.0.0.1", 0)
        try:
            port = server.sockets[0].getsockname()[1]
            reader, writer = await asyncio.wait_for(asyncio.open_connection("127.0.0.1", port), timeout=2)
            writer.write(b"loop")
            await writer.drain()
            echoed = await asyncio.wait_for(reader.readexactly(4), timeout=2)
            writer.close()
            await writer.wait_closed()
            await asyncio.sleep(0)
            if received != [b"loop"] or echoed != b"back":
                raise RuntimeError(f"unexpected data: {received!r}/{echoed!r}")
            return "asyncio 127.0.0.1 loopback"
        finally:
            server.close()
            await server.wait_closed()

    return asyncio.run(exchange())


if __name__ == "__main__":
    tests = [
        ("asyncio.run", test_asyncio_run),
        ("event_loop_create_close", test_loop_create_close),
        ("socket.socketpair", test_socketpair),
        ("socket_loopback", test_loopback_socket),
        ("asyncio_loopback", test_asyncio_loopback),
    ]
    parser = argparse.ArgumentParser()
    parser.add_argument("--test", choices=[name for name, _ in tests], default="all")
    args = parser.parse_args()
    selected = tests if args.test == "all" else [item for item in tests if item[0] == args.test]
    print(json.dumps({"python": sys.version, "tests": [result(name, func) for name, func in selected]}, ensure_ascii=False), flush=True)

import test from 'node:test';
import assert from 'node:assert/strict';
import { WsClient } from '../assets/js/ws-client.js';

class FakeWebSocket {
  static instances = [];
  constructor(url) { this.url = url; this.readyState = 0; FakeWebSocket.instances.push(this); }
  close() { this.readyState = 3; this.closed = true; }
}

test('WSS usa token, filtra otro vehículo y acepta el vehículo seleccionado', () => {
  const originalWebSocket = globalThis.WebSocket;
  try {
    FakeWebSocket.instances = [];
    globalThis.WebSocket = FakeWebSocket;
    const events = [];
    const states = [];
    const client = new WsClient({ vehicleId: 4, token: () => 'jwt-test', onEvent: event => events.push(event), onState: state => states.push(state) });
    client.connect();
    const socket = FakeWebSocket.instances[0];
    assert.match(socket.url, /\/ws\/vehiculo\/4\?token=jwt-test/);
    socket.onopen();
    socket.onmessage({ data: JSON.stringify({ id_vehiculo: 5, event: 'ignored' }) });
    socket.onmessage({ data: JSON.stringify({ id_vehiculo: 4, event: 'accepted' }) });
    assert.deepEqual(events, [{ id_vehiculo: 4, event: 'accepted' }]);
    assert.ok(states.includes('connected'));
    client.disconnect();
    socket.onmessage({ data: JSON.stringify({ id_vehiculo: 4, event: 'stale' }) });
    assert.equal(events.length, 1);
  } finally {
    globalThis.WebSocket = originalWebSocket;
  }
});

test('WSS no se abre sin autenticación', () => {
  const originalWebSocket = globalThis.WebSocket;
  try {
    FakeWebSocket.instances = [];
    globalThis.WebSocket = FakeWebSocket;
    const states = [];
    new WsClient({ vehicleId: 1, token: () => null, onState: state => states.push(state) }).connect();
    assert.deepEqual(states, ['error']);
    assert.equal(FakeWebSocket.instances.length, 0);
  } finally {
    globalThis.WebSocket = originalWebSocket;
  }
});

test('WSS entrega nuevo_movimiento del vehículo seleccionado', () => {
  const originalWebSocket = globalThis.WebSocket;
  try {
    FakeWebSocket.instances = [];
    globalThis.WebSocket = FakeWebSocket;
    const events = [];
    const client = new WsClient({ vehicleId: 1, token: () => 'jwt-test', onEvent: event => events.push(event) });
    client.connect();
    const socket = FakeWebSocket.instances[0];
    socket.onopen();
    socket.onmessage({ data: JSON.stringify({ event: 'nuevo_movimiento', id_vehiculo: 1, id_comando: 11, codigo: 1, entregado: true }) });
    assert.deepEqual(events, [{ event: 'nuevo_movimiento', id_vehiculo: 1, id_comando: 11, codigo: 1, entregado: true }]);
  } finally {
    globalThis.WebSocket = originalWebSocket;
  }
});

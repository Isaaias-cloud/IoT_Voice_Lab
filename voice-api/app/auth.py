from dataclasses import dataclass

import httpx
from fastapi import Header, HTTPException


@dataclass(frozen=True)
class AuthContext:
    token: str
    user: dict
    vehicles: list[dict]


async def authenticate(authorization: str | None, settings) -> AuthContext:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=401, detail="Autenticación requerida.")
    token = authorization.split(" ", 1)[1].strip()
    if not token or len(token) > 4096:
        raise HTTPException(status_code=401, detail="Sesión inválida.")
    headers = {"Authorization": f"Bearer {token}", "Accept": "application/json"}
    try:
        async with httpx.AsyncClient(base_url=settings.iot_api_base_url.rstrip("/"), timeout=8) as client:
            me_response = await client.get("/auth/me", headers=headers)
            if me_response.status_code != 200:
                raise HTTPException(status_code=401, detail="Sesión inválida o vencida.")
            vehicles_response = await client.get("/me/vehiculos", headers=headers)
            if vehicles_response.status_code != 200:
                raise HTTPException(status_code=403, detail="No se pudieron verificar los vehículos autorizados.")
            user = me_response.json()
            vehicles = vehicles_response.json()
    except HTTPException:
        raise
    except httpx.HTTPError:
        raise HTTPException(status_code=503, detail="No se pudo verificar la sesión con la API IoT.")
    if not isinstance(vehicles, list):
        raise HTTPException(status_code=503, detail="La autorización de vehículos no tiene un formato válido.")
    return AuthContext(token=token, user=user, vehicles=vehicles)


async def auth_context(authorization: str | None = Header(default=None)) -> AuthContext:
    from .config import get_settings
    return await authenticate(authorization, get_settings())

from fastapi import HTTPException

from .schemas import CatalogCommand

ALLOWED_CODES = frozenset({0, 1, 2, 3, 4, 5, 6, 8, 9, 10, 12, 13})
BLOCKED_CODES = frozenset({7, 11})


async def get_authorized_catalog(context, vehicle_id: int, settings) -> list[CatalogCommand]:
    import httpx
    allowed_ids = {int(item.get("id_vehiculo")) for item in context.vehicles if item.get("id_vehiculo") is not None}
    if vehicle_id not in allowed_ids:
        raise HTTPException(status_code=403, detail="El vehículo no está autorizado para esta sesión.")
    try:
        async with httpx.AsyncClient(base_url=settings.iot_api_base_url.rstrip("/"), timeout=8) as client:
            response = await client.get(f"/comandos/vehiculo/{vehicle_id}", headers={"Authorization": f"Bearer {context.token}"})
    except httpx.HTTPError:
        raise HTTPException(status_code=503, detail="No se pudo consultar el catálogo autorizado.")
    if response.status_code != 200:
        raise HTTPException(status_code=503, detail="No se pudo consultar el catálogo autorizado.")
    try:
        raw_items = response.json()
        result = []
        for raw in raw_items:
            code = raw.get("codigo")
            if raw.get("activo") is False or type(code) is not int or code not in ALLOWED_CODES or code in BLOCKED_CODES:
                continue
            result.append(CatalogCommand.model_validate({
                "id_comando": raw.get("id_comando"), "id_vehiculo": vehicle_id,
                "codigo": code, "nombre": raw.get("nombre") or "COMANDO", "activo": True,
            }))
    except (TypeError, ValueError):
        raise HTTPException(status_code=503, detail="El catálogo autorizado no tiene un formato válido.")
    if not any(item.codigo == 0 for item in result):
        raise HTTPException(status_code=503, detail="El catálogo no contiene DETENER.")
    return result

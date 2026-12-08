# IA-03.5 — Integración local en el backend principal

Fecha de corte: 2026-12-08 (America/Mexico_City)

## Alcance ejecutado

Con autorización explícita se implementó localmente el endpoint `POST /voice/interpret` en `Proyecto_carrito/python-apis`. La integración conserva los routers REST existentes, el WSS `/ws/vehiculo/{id_vehiculo}`, y las funcionalidades de CONTROL, Vision Lab y Motion Lab.

No se realizó ninguna operación en EC2, Caddy, `FastAPI_IoT`, RDS, GitHub, `.env` de producción ni hardware.

## Contrato

El endpoint usa `multipart/form-data` y Bearer JWT existente:

- `provider`: `gemini` o `groq`.
- `vehicle_id`: entero positivo.
- Exactamente una modalidad: `text` o `audio`.
- Audio limitado por bytes, duración, MIME y firma; requiere `ffprobe` para validar duración.
- Respuesta estricta: `valido`, `transcripcion`, `codigo`, `duracion_ms`, `provider`, `vehicle_id`, `id_comando`, `comando`.

La IA solo propone. No llama el endpoint de movimiento, no escribe historial, no publica WSS y no ejecuta comandos físicos. El catálogo se filtra por vehículo, código autorizado y estado activo; `DETENER` es obligatorio. Los códigos 7 y 11 quedan bloqueados.

## Proveedores y seguridad

- Gemini y Groq se consumen mediante REST con `urllib.request`; no se añadieron SDKs de proveedor.
- Groq usa transcripción REST para audio y después Chat Completions con JSON Schema estricto.
- Las claves se leen únicamente desde variables de entorno; `.env.example` contiene nombres sin secretos.
- Hay timeout, límite de concurrencia, rate limit local, límites de texto/audio y mensajes de error sin credenciales.
- CARRITO, negaciones, múltiples órdenes e inyección se validan antes o después del proveedor según la modalidad.

## Cambios locales

En el backend principal:

- `app/routers/voice.py`
- `app/voice_ai/` (`audio.py`, `providers.py`, `rate_limit.py`, `schemas.py`, `service.py`)
- `app/config.py`, `app/main.py`, `.env.example`, `requirements.txt`
- `tests/test_voice_ai_unit.py`

En IoT Voice Lab solo se actualizaron documentación y registro de estado; el frontend no necesitó cambios de contrato.

## Pruebas realizadas

- Compilación de todos los módulos Python de `app`: correcta, sin escribir bytecode.
- OpenAPI local contiene `/voice/interpret`: correcto.
- Pruebas aisladas IA-03.5 backend: **10 passed**.
- `voice-api` pytest: **12 passed**.
- Frontend Node: **9 passed**.
- La suite backend completa fue intentada como diagnóstico previo; quedó detenida porque `test_cv072b_remote_demo.py` no concluyó en el entorno local. No se reporta como aprobada.

## Paquete y rollback

El paquete local `deploy_voice_ia035` contiene únicamente archivos necesarios, instrucciones, comprobación y rollback. No contiene `.env` real ni claves. El rollback previsto restaura el respaldo local del backend y reinstala la versión previa de dependencias; no se ejecutó.

El despliegue queda pendiente de una autorización independiente para EC2, variables secretas, reinicio, verificación remota y cualquier escritura REST/WSS.

# IA-03 — Despliegue EC2 preparado

El paquete independiente se prepara con `deploy/prepare_voice_package.ps1`. Excluye `.env`, claves y `.venv`. El destino previsto es `C:\voice-api`, Uvicorn escucha en `127.0.0.1:8001` y la tarea es `FastAPI_Voice_Lab`.

## Comandos en EC2

```powershell
Set-ExecutionPolicy -Scope Process Bypass
New-Item -ItemType Directory -Force C:\voice-api | Out-Null
# Copiar aquí el contenido de dist\voice-api por un canal autorizado.
Set-Location C:\voice-api
.\install_voice_api.ps1
# Editar C:\voice-api\.env directamente en EC2; nunca compartir las claves.
.\inventory_sha256.ps1
.\register_voice_task.ps1
```

Antes de ejecutar los dos últimos pasos se requiere autorización del usuario. Deben verificarse la versión de Python, `ffprobe`, disponibilidad del puerto, hashes y respaldo.

## Rutas públicas

- `POST https://api-iot-26.duckdns.org/voice/interpret`
- `https://api-iot-26.duckdns.org/voice/docs`
- `https://api-iot-26.duckdns.org/voice/openapi.json`

La aplicación FastAPI del auxiliar usa esas rutas de documentación y Caddy debe reenviar `/voice/*` al puerto 8001, preservando el enrutamiento existente del backend principal hacia 8000.

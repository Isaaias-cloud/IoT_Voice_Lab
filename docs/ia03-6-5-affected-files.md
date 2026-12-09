# Archivos afectados IA-03.6.5

## Reemplazos funcionales previstos

- `.env.example`
- `app/config.py`
- `app/main.py`
- `app/routers/voice.py`
- `app/voice_ai/__init__.py`
- `app/voice_ai/audio.py`
- `app/voice_ai/providers.py`
- `app/voice_ai/rate_limit.py`
- `app/voice_ai/schemas.py`
- `app/voice_ai/service.py`
- `requirements.txt`
- `tests/test_voice_ai_unit.py`

## Archivos nuevos de procedimiento

- `diagnose-ec2-voice.ps1`
- `prepare-ec2-backup.ps1`
- `configure-voice-keys.ps1`
- `harden-ec2-acl.ps1`
- `rollback-ec2-voice.ps1`
- `DEPENDENCY_INVENTORY.csv`
- `AFFECTED_FILES.csv`
- `README.md`
- `SHA256SUMS.txt`

## Fuera del alcance

- `app/routers/demo_remote.py` permanece local y no se registra en `main.py`.
- No se incluye `.env` real ni ningún secreto.
- No se modifican Vision Lab, Motion Lab, Caddy, RDS, hardware ni configuración productiva.

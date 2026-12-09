# Paquete deploy_voice_ia0365

Paquete local preparado para una futura instalación autorizada en `C:\python-apis`. No contiene `.env` real, API keys, JWT, tokens de dispositivos ni credenciales RDS.

## Contenido

- Archivos funcionales de Voice AI y `app/main.py` compatible con la referencia productiva.
- `python-multipart` acotado por `requirements.txt`; la instalación prevista es exactamente `python-multipart==0.0.34 --no-deps`.
- Scripts PowerShell 5.1 de diagnóstico, respaldo, configuración segura de claves, endurecimiento ACL y rollback.
- `DEPENDENCY_INVENTORY.csv` y `AFFECTED_FILES.csv`.
- `SHA256SUMS.txt` generado después de cerrar el contenido del paquete.

## Regla de compatibilidad

`app/main.py` parte de la copia productiva con SHA-256 `e43d8116cfc58ca128e4b8f79f9572dcc6d03b7c86fe0121bd58276862ec69b5` y agrega únicamente el import y registro de `voice.router`. No registra `demo_remote`; sus archivos no se eliminan ni se modifican.

## Procedimiento previsto, no ejecutado

1. Verificar ACL de `C:\backups` y de los `.env` antes de usar cualquier respaldo.
2. Ejecutar `prepare-ec2-backup.ps1` y conservar su inventario, SDDL, `pip-freeze` y OpenAPI.
3. Instalar solamente con el intérprete de `FastAPI_IoT`:

```powershell
& $python -m pip install --no-deps --disable-pip-version-check python-multipart==0.0.34
```

4. Instalar FFprobe en `C:\tools\ffprobe\ffprobe.exe` después de verificar procedencia y SHA-256; no modificar PATH global.
5. Configurar claves solo con `configure-voice-keys.ps1`, con respaldo protegido y sin reinicio automático.
6. Verificar SHA-256, OpenAPI, health, health DB, REST existente y WSS existente.
7. Usar `harden-ec2-acl.ps1` únicamente tras revisar su inventario; el modo predeterminado es diagnóstico.
8. Usar rollback con la tarea detenida por defecto; `-StartAfterRollback` requiere autorización explícita.

No se ejecutó ningún paso de este procedimiento en EC2.

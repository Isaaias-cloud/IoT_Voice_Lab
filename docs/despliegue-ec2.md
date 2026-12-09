# Despliegue EC2 — referencia no ejecutable desde este repositorio

La arquitectura productiva definitiva utiliza el backend principal ya existente. El directorio `voice-api/` de este repositorio es un auxiliar local histórico y no debe desplegarse como una segunda API ni registrarse como una tarea adicional.

Las correcciones verificadas durante el despliegue real están en [ia04-backend-production-sync.patch](ia04-backend-production-sync.patch). El parche se aplica en el repositorio local del backend principal, no en GitHub Pages.

## Requisito TLS

El backend principal debe tener `certifi==2026.11.20` instalado en el entorno que ejecuta FastAPI. Antes de iniciar Uvicorn, `start_api.bat` debe resolver el `cacert.pem` del mismo intérprete y establecer `SSL_CERT_FILE`. No se debe desactivar la verificación TLS ni fijar una ruta absoluta de AWS en el frontend.

Ejemplo de comprobación local del intérprete, sin mostrar secretos:

```powershell
$python = 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe'
$certifiPem = & $python -c "import certifi; print(certifi.where())"
if (-not (Test-Path -LiteralPath $certifiPem -PathType Leaf)) { throw 'cacert.pem no verificable' }
```

La actualización real de dependencias, `start_api.bat`, servicios y tareas queda fuera de este repositorio y requiere el procedimiento IA-03.6 ya aprobado. No se ejecuta desde GitHub Pages.

## Prepublicación

- Verificar SHA-256 del backend y del paquete autorizado.
- Confirmar `/health`, `/health/db`, OpenAPI, JWT y `POST /voice/interpret` en el entorno autorizado.
- Confirmar Groq operativo y Gemini como alternativa sin contratar facturación.
- No registrar movimientos de prueba, no ejecutar migraciones y no enviar comandos al hardware.
- Mantener rollback y las ACL protegidas documentadas en `docs/ia03-6-8-validacion-integral-despliegue.md`.

# Despliegue EC2 — procedimiento no ejecutado

Requiere autorización expresa antes de cualquier copia, instalación o recarga.

1. Revisar en modo lectura `C:\voice-api`, Caddy, puerto interno y tarea programada existente.
2. Copiar este `voice-api` a una ubicación independiente, crear entorno virtual y configurar `.env` en el servidor.
3. Ejecutar Uvicorn en `127.0.0.1:8001` con una tarea `FastAPI_Voice_Lab` separada.
4. Agregar una ruta Caddy de ejemplo para `/voice/interpret` sin sustituir `/docs`, `/openapi.json` ni WSS principales.
5. Validar configuración, hashes, respaldo y rollback antes de recargar.
6. Comprobar health, CORS, autenticación y límites; no abrir 8001 públicamente.

Rollback: detener la tarea auxiliar, restaurar el Caddyfile respaldado, validar la configuración y comprobar que la API principal sigue disponible. No se modifica RDS.

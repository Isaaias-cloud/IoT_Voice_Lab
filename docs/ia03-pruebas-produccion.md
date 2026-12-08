# IA-03 — Pruebas de producción

Estado de corte: preparado, no ejecutado.

| Prueba | Estado | Evidencia requerida |
|---|---|---|
| Wake word en Chrome Android/escritorio | PENDIENTE | captura sin secretos y log de estado |
| Fallback manual | APROBADO por mocks | pruebas JS/backend |
| Gemini semántico | PENDIENTE | respuesta real y latencia |
| Groq + Whisper semántico | PENDIENTE | respuesta real y latencia |
| API/RDS/WSS | PENDIENTE | estados del frontend |
| Simulación directa | APROBADO por mocks | prueba local sin escritura |
| REST/WSS con dispositivo desconectado | PENDIENTE autorización | HTTP 201 + evento externo |
| Doce códigos permitidos | PENDIENTE autorización | matriz por código |
| Hardware conectado | NO REALIZADO | prohibido |

Secuencia autorizable: iniciar sesión → comprobar API/RDS/WSS → confirmar dispositivo desconectado → probar proveedor en simulación → solicitar autorización separada para escrituras → validar REST/WSS → ejecutar DETENER y desarmar.

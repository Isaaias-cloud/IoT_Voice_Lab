# IA-03.4 — Propuesta de integración en el FastAPI existente

Fecha de diagnóstico: 2026-12-08 (America/Mexico_City)

## Resultado ejecutivo

La integración simplificada es viable sin segundo servidor, puerto 8001, tarea programada nueva ni cambios de Caddy.

El backend principal ya tiene FastAPI, Pydantic 2, JWT, CORS, autorización por vehículo y el catálogo real. La propuesta agrega un router propio bajo `/voice/interpret` al proceso que ya escucha en el puerto 8000. El frontend conserva sus URL actuales y no necesita cambios de transporte.

No se modificó `Proyecto_carrito/python-apis`, no se leyó ningún `.env` real, no se desplegó EC2 y no se realizaron escrituras REST de producción.

## Diagnóstico de ambos proyectos

### IoT Voice Lab

Commit de referencia: `cf11700`.

Contrato que usa actualmente `assets/js/ai-client.js`:

- URL: `POST https://api-iot-26.duckdns.org/voice/interpret`.
- Encabezados: `Accept: application/json` y `Authorization: Bearer ACCESS_TOKEN`.
- Modalidad audio: `multipart/form-data` con `audio`, `provider` y `vehicle_id`.
- Modalidad texto: `multipart/form-data` con `text`, `provider` y `vehicle_id`.
- `provider`: `gemini` o `groq`.
- `vehicle_id`: entero positivo.
- Respuesta usada por el frontend: `valido`, `transcripcion`, `codigo`, `duracion_ms`, `provider`, `vehicle_id`, `id_comando`, `comando`.
- El frontend no envía claves de proveedores y conserva `/vehiculos/{id_vehiculo}/comando` para el envío posterior, después de confirmar o armar control directo.

La palabra `CARRITO` ya se valida en `wake-word-manager.js` y también debe validarse en el servidor para impedir eludir la interfaz.

### Backend principal

Fuente revisada: `Proyecto_carrito/python-apis`.

- FastAPI y Uvicorn ya están instalados por `requirements.txt`.
- Pydantic 2 ya está disponible.
- JWT se valida en `app.security.authenticate_http` mediante `get_auth_context`.
- `authorize_vehicle(context, vehicle_id)` valida propiedad, roles, soporte y reserva.
- `CommandService.list_for_vehicle` consulta el catálogo mediante `sp_obtener_comandos_vehiculo`.
- `AccessRepository.command_by_code` resuelve `id_comando` considerando vehículo, modelo y permiso activo.
- `POST /vehiculos/{id_vehiculo}/comando` usa `require_allowed_command` y es el único transporte que debe ejecutar el frontend.
- CORS ya contempla `https://isaaias-cloud.github.io`.
- No existe actualmente `python-multipart` en `requirements.txt`; es necesario para conservar audio/texto multipart con `UploadFile` y `Form`.

## Archivos que se modificarían después de autorizar

Solo en `C:\Users\agapo\Documents\Tec\Proyecto_carrito\python-apis`:

| Archivo | Cambio mínimo |
|---|---|
| `requirements.txt` | Agregar `python-multipart` con versión compatible. No agregar SDK Gemini/Groq si se usa REST. |
| `app/main.py` | Importar `app.routers.voice` y ejecutar `app.include_router(voice.router)`. |
| `app/config.py` | Leer variables IA y límites, sin valores secretos embebidos. |
| `app/routers/voice.py` | Nuevo router con `POST /voice/interpret`, dependencia JWT y autorización de vehículo. |
| `app/voice_ai/schemas.py` | Nuevos modelos estrictos de propuesta y entrada. |
| `app/voice_ai/service.py` | Validación de activación, catálogo, semántica permitida y resolución de `id_comando`. |
| `app/voice_ai/providers.py` | Clientes REST Gemini/Groq con `urllib.request` en `asyncio.to_thread`, sin registrar secretos. |
| `app/voice_ai/audio.py` | Límite de bytes/MIME/duración; solo si se conserva audio manual. |
| `app/voice_ai/rate_limit.py` | Rate limit por usuario/proveedor, aislado del rate limit de login. |
| `tests/test_voice_interpret.py` | Tests de contrato, mocks, seguridad y ausencia de transporte IoT. |

No se modificarían `app/routers/movimientos.py`, `app/routers/hardware_ws.py`, los stored procedures, RDS, firmware ni los contratos existentes.

## Contrato propuesto

Se conserva el contrato que ya consume Voice Lab:

```text
POST /voice/interpret
Authorization: Bearer ACCESS_TOKEN
Content-Type: multipart/form-data
```

Campos válidos:

- `provider`: `gemini` o `groq`.
- `vehicle_id`: entero positivo.
- exactamente uno de:
  - `text`: texto de reconocimiento que debe contener CARRITO;
  - `audio`: archivo limitado a 2 MiB y 8 segundos.

Respuesta 200:

```json
{
  "valido": true,
  "transcripcion": "Carrito, haz lo contrario de retroceder",
  "codigo": 1,
  "duracion_ms": 1000,
  "provider": "gemini",
  "vehicle_id": 1,
  "id_comando": 25,
  "comando": "AVANZAR"
}
```

Respuesta inválida segura:

```json
{
  "valido": false,
  "transcripcion": "Carrito, avanza y gira",
  "codigo": null,
  "duracion_ms": 0,
  "provider": "groq",
  "vehicle_id": 1,
  "id_comando": null,
  "comando": null
}
```

Errores previstos: 400 modalidad duplicada/ausente, 401 JWT inválido, 403 vehículo no autorizado, 413 entrada excedida, 415 MIME inválido, 429 rate limit, 502 proveedor inválido o respuesta no estructurada, 503 clave ausente, 504 timeout.

## Autenticación y autorización

El router usaría `get_auth_context`, seguido de `authorize_vehicle(context, vehicle_id)`. El proveedor nunca recibiría el JWT.

El catálogo se construiría con `CommandService.list_for_vehicle` y el `id_comando` definitivo se resolvería con `AccessRepository.command_by_code` para el código seleccionado. Se filtrarían códigos 7 y 11, comandos inactivos y respuestas fuera del rango permitido.

El endpoint no llamaría `HistoryService`, `StateService`, `manager.broadcast`, `/vehiculos/{id}/comando` ni ningún método de ejecución. Su única salida sería una propuesta.

Nota: `authenticate_raw_token` del backend actual actualiza `ultimo_uso_en` de la sesión. Esa escritura pertenece a la autenticación existente; no es una escritura de movimiento, estado, historial o WSS. Los tests deben distinguir ambas categorías y verificar que el servicio IA no invoque persistencia de comandos.

## Proveedores sin SDK adicional

### Texto — camino prioritario

- Gemini: `urllib.request` hacia la API REST, modelo `gemini-2.5-flash`, salida JSON Schema.
- Groq: `urllib.request` hacia `/openai/v1/chat/completions`, modelo `openai/gpt-oss-20b`, `response_format` JSON Schema estricto.
- Las llamadas bloqueantes se envolverían con `asyncio.to_thread` y timeout.

### Audio manual — fallback conservado

- Gemini: `inline_data` base64 en la solicitud REST, respetando MIME y límite de bytes.
- Groq: multipart REST a `/audio/transcriptions` con `whisper-large-v3-turbo`, seguido de Chat Completions.
- Se usarían archivos temporales solo cuando el proveedor lo exija y se eliminarían en `finally`.

Así se evita instalar `google-genai` o `groq` en el backend principal. La dependencia adicional estrictamente necesaria para el contrato actual es `python-multipart`.

## Variables de entorno nuevas

Agregar manualmente al `.env` de EC2, sin devolverlas al frontend ni registrarlas:

```dotenv
GEMINI_API_KEY=
GEMINI_MODEL=gemini-2.5-flash
GROQ_API_KEY=
GROQ_CHAT_MODEL=openai/gpt-oss-20b
GROQ_TRANSCRIPTION_MODEL=whisper-large-v3-turbo
VOICE_MAX_AUDIO_BYTES=2097152
VOICE_MAX_AUDIO_SECONDS=8
VOICE_MAX_TEXT_CHARS=500
VOICE_PROVIDER_TIMEOUT_SECONDS=30
VOICE_RATE_LIMIT_PER_MINUTE=6
```

Si las claves están vacías, `/voice/interpret` devolvería 503 para ese proveedor, pero el resto de rutas del backend seguiría iniciando y funcionando.

## Pruebas previstas

1. Contrato multipart audio/texto y rechazo de ambas modalidades simultáneas.
2. JWT ausente, inválido, expirado y vehículo no autorizado.
3. Catálogo sin DETENER, comandos inactivos y códigos 7/11.
4. CARRITO ausente, palabra parcial, pausa y una sola instrucción.
5. Opuestos semánticos y diferencia vehículo/pala.
6. Negaciones, ambigüedad, órdenes múltiples e inyección de prompt.
7. Gemini/Groq mock: respuesta válida, JSON inválido, 429, timeout y clave ausente.
8. Límites de audio/texto y limpieza temporal.
9. Verificación de que no se llama `HistoryService`, `StateService`, WSS ni endpoint de comandos.
10. Regresión del conjunto de pruebas actual del backend principal.
11. Escaneo de secretos en frontend y backend.

## Despliegue y rollback propuestos

1. Respaldar `C:\python-apis`, `requirements.txt`, `.env` y tarea `FastAPI_IoT` sin mostrar secretos.
2. Copiar únicamente los cambios autorizados al backend principal.
3. Instalar `python-multipart` en el entorno virtual existente.
4. Introducir las variables IA directamente en EC2.
5. Ejecutar pruebas y `python -m compileall app`.
6. Reiniciar exclusivamente `FastAPI_IoT` después de autorización.
7. Verificar `/health`, `/docs`, `/voice/interpret`, login, catálogo y WSS.
8. Si falla: restaurar archivos y `.env` respaldados, reinstalar dependencias previas y reiniciar la tarea original.

No se requiere cambiar Caddy porque `/voice/interpret` viviría en el mismo proceso y dominio que el backend actual.

## Riesgos

- El proceso principal asumiría el costo y timeout de la IA; por eso debe existir límite de concurrencia.
- `python-multipart` es requisito de arranque para Form/UploadFile; debe probarse en la versión de FastAPI instalada.
- Una dependencia o import de proveedor mal configurado podría romper el arranque; por eso se recomienda REST estándar y lectura perezosa de claves.
- El rate limit local en memoria no es distribuido entre procesos; si EC2 ejecuta varios workers, debe mantenerse un único worker o usar un almacenamiento compartido aprobado.
- La autenticación existente actualiza uso de sesión; eso debe quedar documentado como efecto colateral separado de la ausencia de movimientos.
- La documentación actual de Gemini puede priorizar Interactions API; se debe verificar la ruta REST exacta de la versión elegida antes del despliegue.

## Autorización requerida para la siguiente fase

Antes de editar el backend principal se requiere autorización explícita para:

- modificar los archivos enumerados;
- instalar `python-multipart` en el entorno de producción;
- editar `.env` directamente en EC2;
- reiniciar `FastAPI_IoT`;
- ejecutar pruebas remotas de interpretación.

La autorización no incluye escrituras de comandos ni conexión de hardware; esas acciones requerirían una autorización posterior independiente.

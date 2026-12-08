# IA-03.5.1 — Validación de regresiones y preparación final para AWS

Fecha de corte: 2026-12-08 (America/Mexico_City)

## Dictamen

**APTO CON OBSERVACIONES.** La integración local no introduce regresiones observables: la suite completa termina correctamente en el commit anterior, en el actualizado y en el directorio principal. El despliegue no queda autorizado ni validado en EC2: permanecen pendientes la configuración segura de claves, ACL del `.env`, herramientas y pruebas remotas, y los escenarios omitidos por requerir Docker o servicios externos.

## 1. Diagnóstico de la prueba reportada como bloqueada

Prueba: `tests/test_cv072b_remote_demo.py`.

Se ejecutó con `pytest -q -s` y timeout de 15 segundos en dos worktrees aislados:

| Versión | Resultado | Tiempo de pytest |
|---|---:|---:|
| `2744336` | 6 passed | 0.69 s |
| `c1d7a84` | 6 passed | 0.87 s |

No se reprodujo un bloqueo, fallo asíncrono, espera de WebSocket, thread sin liberar ni conexión externa. La prueba usa `FakeManager`, monkeypatch de autorización/catálogo y `asyncio.run`; no requiere RDS, EC2, hardware, Gemini ni Groq.

Clasificación: **D — no concluyente / dependiente del entorno de ejecución**. Durante el diagnóstico inicial sí se observó un problema local de permisos al crear `.pyc` en `__pycache__`; la comparación con worktrees, `python -B` y timeout terminó correctamente. No se modificó ni desactivó la prueba.

## 2. Comparación de regresión

Suite completa `pytest tests -vv -s --maxfail=1`, con timeout externo de 20 segundos por proceso:

| Versión | Passed | Skipped | Warnings | Tiempo |
|---|---:|---:|---:|---:|
| `2744336` | 166 | 43 | 2 | 3.19 s |
| `c1d7a84` | 176 | 43 | 2 | 3.61 s |

La diferencia de 10 pruebas corresponde a `tests/test_voice_ai_unit.py`. La suite del directorio principal en `c1d7a84`, con bytecode deshabilitado para evitar el problema local de caché, terminó en **176 passed, 43 skipped, 2 warnings, 15.84 s**.

Las 43 omitidas corresponden a escenarios que requieren Docker local, base de datos o servicios no disponibles en esta validación. No se contabilizan como aprobadas.

También pasaron:

- `voice-api`: 12 pruebas.
- Frontend Node: 9 pruebas.
- Pruebas aisladas IA: 10 pruebas.
- Compilación Python desde fuente y presencia de `/voice/interpret` en OpenAPI.

## 3. Auditoría de `POST /voice/interpret`

Evidencia principal en `Proyecto_carrito/python-apis`:

- Ruta y autenticación: `app/routers/voice.py:25-32`.
- Límite `Content-Length`, rate limit, texto y lectura acotada de audio: `app/routers/voice.py:34-55`.
- Concurrencia y timeout: `app/routers/voice.py:58-78`.
- Catálogo autorizado y códigos bloqueados: `app/voice_ai/service.py:10-61`.
- Propuesta semántica estricta: `app/voice_ai/service.py:64-126` y `app/voice_ai/schemas.py:8-21`.
- REST Gemini/Groq sin SDK adicional: `app/voice_ai/providers.py:79-157`.
- Duración real mediante `ffprobe`: `app/voice_ai/audio.py:22-61`.

Confirmado por código y pruebas:

- No llama el endpoint de movimiento, `HistoryService`, `StateService`, WSS ni `broadcast`.
- No puede seleccionar códigos fuera del catálogo autorizado; `DETENER` debe existir y los códigos 7 y 11 están bloqueados.
- Las llamadas bloqueantes de proveedor usan `asyncio.to_thread`; el handler aplica semáforo y timeout.
- El audio se limita a 2 MiB, MIME, firma y 8 segundos; el texto se limita a 500 caracteres.
- Las claves son opcionales para iniciar la aplicación; una clave ausente produce 503 solo al solicitar ese proveedor.
- Los logs solo registran proveedor, vehículo, validez, latencia y tipo de error; no registran API keys, JWT ni audio.
- `call_procedure` cierra cursor y conexión propia en `app/database.py:120-132`; la llamada externa ocurre después de construir el catálogo.

Garantías que no pueden verificarse solo localmente:

- El límite de cuerpo multipart se aplica mediante `Content-Length` y lectura acotada dentro del handler; no es un límite de streaming del servidor ASGI/proxy antes del parseo multipart.
- La autenticación existente puede actualizar el uso de sesión mediante `touch_session`; esto es un efecto lateral del JWT preexistente, no una escritura de movimiento, historial o comando de IA.
- No se verificaron límites de Caddy, ACL de Windows, tarea `FastAPI_IoT`, rendimiento de EC2 ni disponibilidad/cuota de Gemini/Groq.

## 4. Compatibilidad local con EC2

Referencia solicitada: Windows Server, Python 3.14.8, Uvicorn 0.30.6, puerto 8000, un worker y Caddy como proxy.

Comprobación local disponible: Python 3.14.7, Uvicorn 0.30.6, FastAPI 0.143.1, Pydantic 2.14.1, `python-multipart` 0.0.34 y `ffprobe` en `C:\ffmpeg\bin\ffprobe.exe`.

Conclusiones:

- `python-multipart>=0.0.9,<1` está instalado y funciona localmente con el contrato FastAPI multipart.
- No se requieren SDKs Gemini/Groq adicionales.
- `ffprobe` sí es requisito operativo para validar duración real del audio; debe existir en PATH o configurarse `VOICE_FFPROBE_PATH`.
- La compatibilidad con Python 3.14.8 se infiere de la prueba local en 3.14.7, pero no se certifica sin ejecutar en EC2.

## 5. Inventario del paquete

Paquete: `C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia035`.

Contiene 16 archivos: 15 archivos con líneas en `SHA256SUMS.txt` y el propio manifiesto. El manifiesto fue verificado; su SHA-256 independiente es `d1468efc258cad4d3f83e376fdce502747c9f689db66a8f3a357f00ebe61d291`.

| Archivo | Origen | Destino previsto | Clasificación |
|---|---|---|---|
| `.env.example` | backend principal | `C:\python-apis\.env.example` | reemplazo |
| `app/config.py` | backend principal | `C:\python-apis\app\config.py` | reemplazo |
| `app/main.py` | backend principal | `C:\python-apis\app\main.py` | reemplazo |
| `app/routers/voice.py` | backend principal | `C:\python-apis\app\routers\voice.py` | nuevo |
| `app/voice_ai/*.py` | backend principal | `C:\python-apis\app\voice_ai\` | nuevos |
| `requirements.txt` | backend principal | `C:\python-apis\requirements.txt` | reemplazo |
| `tests/test_voice_ai_unit.py` | backend principal | `C:\python-apis\tests\test_voice_ai_unit.py` | nuevo |
| `install-local.ps1`, `rollback-local.ps1` | paquete | no copiar a runtime | procedimiento |
| `README.md`, `SHA256SUMS.txt` | paquete | no copiar a runtime | documentación/inventario |

No contiene `.env` real, grabaciones, API keys, JWT, credenciales ni archivos de hardware.

SHA-256 exactos de los 15 archivos listados en el manifiesto:

```text
cb9f725a61d369203f72bd084ea424acfaca2f0f8858b35c966b9b9a733df3fc  .env.example
766b4b950afab7fdb8b96adec08232eec6e69bc2e7f21968d31daa4a62924222  app/config.py
d9f87877108f3e5c21ca3154bcbb3032fdc079bb3e6f34f05d6c061bf75b8116  app/main.py
01b78b42cfeba28615e7822330e7a9c53d0f36385b1afa6dcb0c0c5a32a8a580  app/routers/voice.py
a974b6759acccf7753ea81926be55f13d3a0744fdde2db0165a1222feb608398  app/voice_ai/__init__.py
4468569b0f7c6ffa09ec1c0b4c846505ad94c6b43b45a02eb962f37cabc813c5  app/voice_ai/audio.py
a3d76c67f876d2943d05843ca1af9d9a440170348bd70138937a041d83aee591  app/voice_ai/providers.py
6d87029e0b975fd8ea8a048070a3a4a21fe0c480cd6896d86664996d67c57de3  app/voice_ai/rate_limit.py
dfdead405e0c3ccd574e5b7c47168b5694c0272875aade9106ac5b2f6cadb298  app/voice_ai/schemas.py
5ad2cfc8c12fb250bd3d517574e195a791b39aee78bb7deee974bb77c4aad41f  app/voice_ai/service.py
44488d713ad256ecf434f53c04801c451f48f8e89f3f400037058a77939ce06b  requirements.txt
87fade0fb9cf39d790c4ec7a2905f698e73f06ab922b56342666a2cce51d0c2e  tests/test_voice_ai_unit.py
a3ed99334e10d649f13e249ab36fd7bf4cd6e869deb737f94db81c6294d1088e  install-local.ps1
115761c364dc3e82e0b256bb01683379e1d5d77e9757bccdf2898263c6337b34  rollback-local.ps1
5635b28754d98dffbd1a3ca9c9bd0a322f954d9a0214bcf040a4078e408ab70e  README.md
```

## 6. Respaldo, instalación y rollback

No se ejecutaron estos procedimientos.

```powershell
$pkg = 'C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia035'
powershell -ExecutionPolicy Bypass -File "$pkg\install-local.ps1" `
  -BackendPath 'C:\python-apis' `
  -BackupPath 'C:\python-apis-backups\voice_ia035_YYYYMMDD_HHmmss'
```

El instalador respalda solo los archivos que reemplaza, copia el paquete y no toca `.env` ni reinicia servicios.

```powershell
powershell -ExecutionPolicy Bypass -File "$pkg\rollback-local.ps1" `
  -BackendPath 'C:\python-apis' `
  -BackupPath 'C:\python-apis-backups\voice_ia035_YYYYMMDD_HHmmss'
```

El rollback restaura archivos respaldados y elimina del runtime los archivos IA nuevos que no existían en el respaldo.

## 7. Procedimiento pendiente para API keys

No ejecutado. En una ventana autorizada de EC2:

1. Verificar ACL de `C:\python-apis\.env` y del directorio de respaldos con `Get-Acl`; no imprimir el contenido del archivo.
2. Crear un respaldo con ACL equivalente o más restrictiva, sin mostrarlo en consola.
3. Leer cada clave mediante `Read-Host -AsSecureString`, convertirla solo en memoria del proceso y actualizar únicamente `GEMINI_API_KEY` y `GROQ_API_KEY`, reemplazando una entrada existente en vez de duplicarla.
4. No usar claves literales en comandos, argumentos, scripts almacenados ni historial de PowerShell; no copiar el `.env` del servicio auxiliar.
5. Verificar ausencia de duplicados mediante nombres de variables, sin mostrar valores; volver a revisar ACL del archivo y respaldo.
6. Reiniciar `FastAPI_IoT` y verificar `/health`, `/docs`, `/voice/interpret`, autenticación y WSS solo con autorización independiente.

## 8. Estado Git y restricciones

- Backend: rama `VerREADME`, limpio, commit `c1d7a84`.
- IoT Voice Lab: rama `main`, limpio, commit `d120832`.
- Worktrees de comparación: `python-apis-old` en `2744336` y `python-apis-new` en `c1d7a84`.
- No hubo push, AWS, Caddy, RDS productivo, hardware, Gemini/Groq real ni cambios en CONTROL, Vision Lab, Motion Lab o CV-07.2.

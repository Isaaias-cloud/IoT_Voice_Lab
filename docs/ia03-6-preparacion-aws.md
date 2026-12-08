# IA-03.6 — Preparación del despliegue en AWS EC2

Fecha de corte: 2026-12-08 (America/Mexico_City)

## Dictamen de fase

**Procedimientos preparados; ejecución detenida antes de producción.** No se accedió a EC2, RDS, Caddy ni `FastAPI_IoT`. No se instalaron dependencias, no se modificó `.env`, no se reinició ningún servicio y no se llamaron Gemini/Groq.

La corrección IA-03.6.1 del diagnóstico está documentada en `docs/ia03-6-1-correccion-diagnostico-ec2.md`.

El código funcional local y el paquete `deploy_voice_ia035` no fueron modificados en esta fase. Se agregaron únicamente documentación y scripts PowerShell bajo `docs/ia03-6/`.

## Scripts preparados

Todos son compatibles con Windows PowerShell 5.1 y fueron parseados localmente con `powershell.exe` 5.1. Ninguno fue ejecutado contra EC2.

### Diagnóstico de solo lectura

[diagnose-ec2-voice.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/diagnose-ec2-voice.ps1)

Verifica Windows, cuenta actual, Python de `FastAPI_IoT`, FastAPI/Uvicorn/Pydantic/python-multipart, ffprobe, tarea programada, procesos, Caddy, puertos 80/443/8000, disco, rutas, `.env` sin contenido, ACL, presencia de variables IA, `/health`, `/health/db`, OpenAPI y coincidencia SHA-256 con el paquete.

No muestra argumentos de procesos, secretos, JWT, encabezados ni contenido de `.env`. `/health/db` se consulta únicamente mediante el endpoint local existente; el script no realiza consultas directas a RDS ni POST.

Comando previsto en EC2:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\diagnostics\diagnose-ec2-voice.ps1 `
  -BackendPath C:\python-apis `
  -PackagePath C:\deploy_voice_ia035 `
  -PythonPath 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe' `
  -CaddyPath C:\caddy `
  -TaskName FastAPI_IoT
```

### Respaldo previo

[prepare-ec2-backup.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/prepare-ec2-backup.ps1)

Es un script separado y mutante, reservado para una autorización posterior. Crea `C:\backups\FastAPI_IoT_voice_ia036_YYYYMMDD_HHmmss`, protege el directorio contra herencia y principales amplios, guarda archivos reemplazados, `.env`, tarea programada, `pip freeze`, ACL originales, OpenAPI anterior y un manifiesto SHA-256. Aborta si falta `.env`, la tarea, Python, OpenAPI, el paquete o si el respaldo queda incompleto/inseguro.

No imprime el contenido del `.env`, argumentos de la tarea ni secretos.

Comando previsto, solo después de autorizarlo:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\diagnostics\prepare-ec2-backup.ps1 `
  -BackendPath C:\python-apis `
  -BackupRoot C:\backups `
  -PackagePath C:\deploy_voice_ia035 `
  -TaskName FastAPI_IoT
```

### Configuración segura de claves

[configure-voice-keys.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/configure-voice-keys.ps1)

Separa la incorporación de `GEMINI_API_KEY` y `GROQ_API_KEY` del despliegue. Solicita las claves con `Read-Host -AsSecureString`, no las recibe como argumentos, no las muestra, evita duplicados, conserva codificación/formato, fija los tres nombres de modelo y verifica que la ACL no cambie. No copia el `.env` local.

No se ejecutó.

### Rollback completo

[rollback-ec2-voice.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/rollback-ec2-voice.ps1)

Restaura archivos y `.env` desde el respaldo, verifica SHA-256, restaura ACL y definición de `FastAPI_IoT`, reinicia la tarea únicamente cuando se ejecute de forma autorizada y compara `/health`, `/health/db` y las rutas OpenAPI con el estado anterior. No desinstala automáticamente dependencias compartidas.

## Resultado esperado del diagnóstico

| Comprobación | Resultado que autoriza continuar | Bloqueo |
|---|---|---|
| Python de `FastAPI_IoT` | Ruta absoluta identificada; misma ruta para pip y pruebas | Wrapper desconocido o Python no accesible |
| Versiones | Uvicorn 0.30.6; FastAPI/Pydantic compatibles; `python-multipart` ausente o 0.0.34 | Conflictos de dependencias |
| ffprobe | Presente y ejecutable por la cuenta de la tarea | Ausente o solo disponible para otra cuenta |
| ACL | `.env` sin Allow para principales amplios; respaldo protegible | `Everyone`, `Users`, `Authenticated Users` u otro acceso amplio |
| Health/OpenAPI | `/health` responde; `/health/db` queda documentado; OpenAPI es legible | Backend detenido o OpenAPI inesperado |
| Paquete | Todos los SHA coinciden | Falta, diferencia o paquete incompleto |
| Puertos/procesos | 80/443/8000 y Caddy/FastAPI coinciden con el diseño | Conflicto o proceso desconocido |
| Respaldo | Manifiesto completo, `.env`, tarea, ACL y OpenAPI presentes | Cualquier componente faltante |

La presencia de `/voice/interpret` antes de instalar debe considerarse una condición de revisión: puede indicar un despliegue previo o una divergencia, y no debe sobrescribirse sin decisión explícita.

## FFprobe

El código usa `shutil.which(VOICE_FFPROBE_PATH)`; por defecto busca `ffprobe` en PATH y permite una ruta absoluta mediante esa variable. Si falta, una solicitud de audio responde 503 indicando que la validación de duración requiere ffprobe; el backend puede iniciar y la modalidad de texto no depende de ffprobe.

No se instalará automáticamente. Si el diagnóstico lo marca ausente, el operador deberá obtener una distribución aprobada de FFmpeg, verificar su SHA-256 en un equipo de confianza, instalarla en una ruta controlada, comprobar ejecución bajo la cuenta de `FastAPI_IoT` y configurar `VOICE_FFPROBE_PATH` solo con autorización. No se modificará PATH global de forma automática.

## Instalación prevista

Los 16 archivos existentes del paquete se mantienen sin regenerar. Los 12 archivos funcionales se copiarían a `C:\python-apis`; `README.md`, `SHA256SUMS.txt` y los scripts `install-local.ps1`/`rollback-local.ps1` son documentación/procedimientos y no deben copiarse al runtime.

Para instalar exactamente `python-multipart` con el mismo Python que usa la tarea, después del respaldo y autorización:

```powershell
$python = 'C:\ruta\exacta\python.exe'
& $python -m pip freeze | Out-File C:\backups\voice_ia036_pip_before.txt -Encoding UTF8
& $python -m pip install --no-deps --disable-pip-version-check python-multipart==0.0.34
& $python -c "import importlib.metadata as m; print(m.version('python-multipart'))"
```

El primer comando debe usar la ruta observada en la tarea. No se actualizarán otras dependencias indiscriminadamente. Si EC2 no tiene salida a Internet, se usará un wheel aprobado transferido por separado y `--no-index --find-links`, con SHA-256 verificado.

Después se copiarán únicamente los archivos funcionales, se ejecutará la suite local disponible, se verificará `/health`, y el reinicio controlado de `FastAPI_IoT` quedará para una autorización independiente.

## Inventario del paquete

El inventario completo, destino exacto, clasificación y SHA-256 están en [IA-03.5.1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-5-1-validacion-regresiones.md) y [SHA256SUMS.txt](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/Proyecto_carrito_backups/deploy_voice_ia035/SHA256SUMS.txt). El manifiesto se verificó nuevamente sin diferencias.

Archivos funcionales a `C:\python-apis`:

- Reemplazo: `.env.example`, `app/config.py`, `app/main.py`, `requirements.txt`.
- Nuevos: `app/routers/voice.py`, los seis archivos de `app/voice_ai/` y `tests/test_voice_ai_unit.py`.
- Solo paquete: `README.md`, `SHA256SUMS.txt`, `install-local.ps1`, `rollback-local.ps1`.

No contiene secretos, `.env` real, grabaciones, JWT, credenciales ni firmware.

## Estado y restricciones

- Backend local: `c1d7a84`, limpio.
- IoT Voice Lab: documentación IA-03.6 pendiente de commit al cerrar esta fase.
- No se modificó código funcional local.
- No se accedió a EC2, RDS, Caddy ni GitHub remoto.
- No se llamaron Gemini/Groq ni se enviaron comandos al carrito.

La fase termina aquí. Se requiere el resultado real de `diagnose-ec2-voice.ps1` antes de considerar IA-03.7 o cualquier instalación/reinicio.

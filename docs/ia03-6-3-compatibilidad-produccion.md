# IA-03.6.3 — Compatibilidad final con producción

Fecha de corte: 2026-12-08 (America/Mexico_City)

## Alcance y estado

Esta fase fue exclusivamente local. El diagnóstico real de EC2 y sus resultados fueron proporcionados para revisión; no se accedió a AWS, RDS, GitHub remoto ni hardware. No se instalaron dependencias, no se modificaron `.env`, ACL, servicios o tareas programadas, y no se ejecutaron solicitudes reales a Gemini o Groq.

El resultado no autoriza todavía ningún despliegue. `app/main.py` productivo requiere comparación controlada antes de continuar.

## 1. Comparación de archivos

Se calcularon SHA-256 del checkout local del commit `2744336` sin alterar el directorio de trabajo. El checkout usa CRLF; por eso se calculó también la huella con CRLF normalizado a LF. La normalización es únicamente una comparación diagnóstica y no reemplaza la comparación byte a byte del archivo productivo.

| Archivo | EC2 reportado | Baseline 2744336, bytes locales | Baseline 2744336, LF normalizado | Paquete/commit actualizado | Resultado |
|---|---|---|---|---|---|
| `app/config.py` | `253bdce43d93c48e3e34076efc4d2edf79270a5425918c72e36711e017e3e7eb` | `7fc050abcffc7155db5c29e39a1fd726c7f5a1fbe6cfb480d2ce732206ae0764` | `253bdce43d93c48e3e34076efc4d2edf79270a5425918c72e36711e017e3e7eb` | `766b4b950afab7fdb8b96adec08232eec6e69bc2e7f21968d31daa4a62924222` | `TARGET_MATCH_BASELINE` tras normalizar CRLF/LF |
| `app/main.py` | `e43d8116cfc58ca128e4b8f79f9572dcc6d03b7c86fe0121bd58276862ec69b5` | `e28beda5bfff17aa95b2fc37ae0a9217202bbf02b9b543551cd6010cfe44a104` | `14ddcaff4dd3a46ad5f6595969b2a586fb15ea8412be52bec3c1096fc24a9520` | `d9f87877108f3e5c21ca3154bcbb3032fdc079bb3e6f34f05d6c061bf75b8116` | `TARGET_UNEXPECTED_DIFF` / `REQUIERE_REVISION` |
| `requirements.txt` | `895b5649de6ecdc8b009cf4b4fae2e59ec2979ab59c234a4b24492a8efe0b3e5` | `3c5b727729efd7b124fe04829902930256920603728c449ce1a0e4f5af167e07` | `895b5649de6ecdc8b009cf4b4fae2e59ec2979ab59c234a4b24492a8efe0b3e5` | `44488d713ad256ecf434f53c04801c451f48f8e89f3f400037058a77939ce06b` | `TARGET_MATCH_BASELINE` tras normalizar CRLF/LF |

`app/config.py` y `requirements.txt` corresponden al baseline anterior, no al paquete actualizado. `app/main.py` no coincide con ninguna de las dos versiones conocidas. No se asume que la diferencia sea irrelevante: se solicita el archivo productivo `app/main.py` para comparación controlada de contenido, codificación y finales de línea. No se reemplaza ningún archivo.

## 2. Integridad del paquete transferido

Paquete local: `C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia035`

- SHA-256 local de `SHA256SUMS.txt`: `d1468efc258cad4d3f83e376fdce502747c9f689db66a8f3a357f00ebe61d291`.
- SHA-256 reportado por EC2: `D1468EFC258CAD4D3F83E376FDCE502747C9F689DB66A8F3A357F00EBE61D291`.
- Entradas verificadas: 15.
- Coincidencias: 15.
- Faltantes: 0.
- Diferencias: 0.

Resultado: `PACKAGE_MATCH`. La coincidencia demuestra integridad de la transferencia del paquete; no demuestra que el paquete ya esté instalado ni que el backend productivo corresponda al commit actualizado.

## 3. Compatibilidad de dependencias

| Componente | EC2 reportado | Entorno de las 176 pruebas aprobadas | Evaluación |
|---|---:|---:|---|
| Python | 3.14.8 | 3.14.7 | Diferencia de parche; requiere smoke test posterior, sin indicio de incompatibilidad por `python-multipart`. |
| FastAPI | 0.142.2 | 0.143.1 | La versión productiva satisface `fastapi>=0.115.0`; la versión menor no fue cambiada. |
| Uvicorn | 0.30.6 | 0.30.6 | Coincide. |
| Pydantic | 2.14.1 | 2.14.1 | Coincide. |
| `python-multipart` | Ausente | 0.0.34 | Falta únicamente la dependencia prevista. |

La metadata local de `python-multipart==0.0.34` no declara dependencias (`Requires-Dist: None`). `requirements.txt` permite `>=0.0.9,<1`, por lo que `0.0.34` es una versión válida. Para evitar actualizaciones transitivas, la instalación autorizada deberá usar el mismo intérprete de `FastAPI_IoT`, versión exacta y `--no-deps`:

```powershell
$python = 'C:\ruta\exacta\python.exe'
& $python -m pip install --no-deps --disable-pip-version-check python-multipart==0.0.34
```

Ese comando no se ejecutó. Como FastAPI productivo es `0.142.2` y las pruebas usaron `0.143.1`, después de una eventual instalación deberá hacerse un smoke test local de importación y un smoke test productivo autorizado; no se deben actualizar las demás dependencias automáticamente.

## 4. FFprobe

El código real de `app/voice_ai/audio.py` importa `VOICE_FFPROBE_PATH` desde `app/config.py`. La configuración exacta es:

```python
VOICE_FFPROBE_PATH = os.getenv("VOICE_FFPROBE_PATH", "ffprobe").strip()
```

La resolución se hace con `shutil.which(VOICE_FFPROBE_PATH)`. Si la variable contiene una ruta absoluta, se puede usar directamente; la ejecución final recibe esa ruta en una lista de argumentos y no usa una shell. La llamada invoca únicamente `ffprobe` con `-show_entries format=duration` y alimenta el audio por `stdin`.

Comportamiento confirmado:

- Tamaño máximo: 2 MiB (`VOICE_MAX_AUDIO_BYTES=2097152`).
- Duración máxima: 8 segundos (`VOICE_MAX_AUDIO_SECONDS=8`).
- MIME declarados: `audio/webm`, `audio/ogg`, `audio/mp4`, `audio/mpeg`, `audio/wav`, `audio/x-wav`, `audio/flac` y `audio/aac`.
- Firmas inspeccionadas: WebM, Ogg, RIFF/WAV, MP4, ID3/MP3 y FLAC.
- Sin ffprobe: las solicitudes de audio responden HTTP 503 indicando que falta la validación de duración.
- Texto: no pasa por `audio.py`; no necesita ffprobe.
- Observación no modificada: `audio/aac` está declarado como MIME permitido, pero la función de firmas no reconoce una firma ADTS AAC específica.

La ruta propuesta `C:\tools\ffprobe\ffprobe.exe` es compatible con la variable y no requiere modificar el PATH global. Debe usarse una distribución Windows x64 aprobada por la organización, preferentemente un build estático de FFmpeg/ffprobe obtenido de una fuente confiable. Antes de transferirla:

1. Obtener el archivo en un equipo de confianza y conservar la fuente, versión y fecha.
2. Calcular SHA-256 del archivo original.
3. Transferir el mismo archivo a `C:\tools\ffprobe\ffprobe.exe`.
4. Calcular SHA-256 nuevamente en EC2 y compararlo con el original.
5. Ejecutar, bajo la cuenta de `FastAPI_IoT`, `C:\tools\ffprobe\ffprobe.exe -version`.
6. Configurar `VOICE_FFPROBE_PATH=C:\tools\ffprobe\ffprobe.exe` únicamente después de una autorización independiente.

Un build estático requiere normalmente solo `ffprobe.exe`. Si la distribución elegida es dinámica y trae DLL, deben conservarse las DLL que el propio ejecutable requiera en su directorio; no se debe copiar solo el EXE sin verificarlo. El código no invoca `ffmpeg.exe` ni requiere otros binarios para el flujo de audio mostrado. No se descargó ni instaló FFprobe.

## 5. Scripts revisados y SHA-256

El contenido completo actualizado está en estos archivos locales; se conservaron en UTF-8 con BOM para Windows PowerShell 5.1:

- [prepare-ec2-backup.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/prepare-ec2-backup.ps1) — `a528d3d74f3ebb93bac46cf88c91ab0cb2777ce8c18e5125042fa94fa15ba307`.
- [configure-voice-keys.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/configure-voice-keys.ps1) — `c2370b51c8a5d0049e1378fae6106a01b7b230703092782ba682fbbaaa04c33e`.
- [rollback-ec2-voice.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/rollback-ec2-voice.ps1) — `35461f963c870af7a010c053922ec498f3119f9af74f4df03179a741b5c8a147`.

Como referencia, el diagnóstico corregido es [diagnose-ec2-voice.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/diagnose-ec2-voice.ps1), SHA-256 `ab4e6262741d20b0a73ea22329f314d3cd41a691bfc35e3750ab3e6cb619d5d9`. El harness aislado es [test-diagnose-ec2-voice.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/test-diagnose-ec2-voice.ps1), SHA-256 `b8396b2f95c93bc5a588fc7ed9e79e5dfd620b65d7483137c551459951859726`.

## 6. Validaciones locales y límites

- Harness IA-03.6.1: 22 pruebas aisladas aprobadas.
- Suite del backend actualizado: 176 aprobadas y 43 omitidas; no se repitió contra EC2.
- Paquete: 15/15 entradas SHA-256 coincidentes.
- No se ejecutó `start_api.bat`.
- No se realizaron instalaciones, reinicios, cambios de ACL, cambios de `.env`, cambios de Caddy, solicitudes reales a proveedores ni escrituras de hardware.
- No se modificó código funcional del backend durante IA-03.6.3.

## 7. Transferencia y ejecución futura

No se ejecuta ningún comando de transferencia o producción en esta fase. Cuando exista autorización separada, se deberán transferir sin renombrar los 16 archivos de `deploy_voice_ia035` a `C:\deploy_voice_ia035` y el diagnóstico a `C:\diagnostics\ia03-6`; después se verifica `SHA256SUMS.txt` y se usa el intérprete exacto observado en la tarea:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\diagnostics\ia03-6\diagnose-ec2-voice.ps1 `
  -BackendPath C:\python-apis `
  -PackagePath C:\deploy_voice_ia035 `
  -BaselinePath C:\diagnostics\python-apis-2744336 `
  -PythonPath 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe' `
  -CaddyPath C:\caddy `
  -TaskName FastAPI_IoT `
  -HealthBaseUrl http://127.0.0.1:8000
```

Antes de cualquier copia o reinicio queda pendiente recibir `app/main.py` productivo y resolver su diferencia no controlada.

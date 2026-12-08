# IA-03.6.1 — Corrección del diagnóstico EC2

Fecha de corte: 2026-12-08 (America/Mexico_City)

## Resultado

El diagnóstico fue corregido sobre el commit `6a94b88`. No se modificó código funcional del backend, no se accedió a AWS/RDS/GitHub, no se ejecutó `start_api.bat`, no se instalaron dependencias y no se modificaron `.env`, ACL ni servicios productivos.

## Cambios principales

### Python y `start_api.bat`

- Se añadió `-PythonPath`, con valor conocido por defecto `C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe`.
- BAT, CMD y PS1 nunca se ejecutan ni se resuelven como Python.
- Si la tarea usa `C:\python-apis\start_api.bat`, el archivo se lee únicamente con `ReadAllText`; se buscan candidatos `python.exe` sin mostrar su contenido.
- El ejecutable seleccionado se valida ejecutándolo solo con `python.exe -B -c` para demostrar `sys.executable` y versión; nunca se inicia FastAPI.
- Se inspeccionan procesos Python identificables por ruta backend y se compara `ExecutablePath` con `PythonPath`. Si no hay evidencia suficiente, el estado es `NO_VERIFICABLE`.

### ACL por SID

La auditoría ya no depende de nombres localizados. Usa los SID:

- `S-1-1-0` — Everyone.
- `S-1-5-11` — Authenticated Users.
- `S-1-5-32-545` — BUILTIN Users.
- `S-1-5-32-546` — BUILTIN Guests.
- `S-1-5-7` — Anonymous Logon.

Se cuentan reglas Allow y Deny, herencia, lectura, escritura, eliminación, cambio de permisos y SID no resuelto. El diagnóstico devuelve `REQUIERE_REVISION` cuando no calcula acceso efectivo; desactivar herencia por sí solo nunca se considera suficiente.

Se revisan `.env`, backend, `C:\backups` y todos los respaldos bajo esa ruta cuyo nombre sea `.env`, sin leer su contenido.

### FFprobe

`app/voice_ai/audio.py` usa `shutil.which(VOICE_FFPROBE_PATH)` y después ejecuta el binario con `subprocess.run`, `shell=False` implícito, entrada por `stdin`, timeout de 4 segundos y argumentos fijos.

El diagnóstico separa:

- disponibilidad para el PATH del proceso actual;
- disponibilidad para el PATH de sistema;
- resolución de `VOICE_FFPROBE_PATH` sin mostrar su valor;
- disponibilidad efectiva para el proceso productivo: `NO_VERIFICABLE`, porque no se inicia el backend ni se suplanta la cuenta de la tarea.

Si falta ffprobe, el endpoint de audio devuelve 503; no se instala ni se modifica PATH.

### SHA-256 y baseline

El diagnóstico separa:

- `PACKAGE_MATCH`, `PACKAGE_HASH_MISMATCH`, `PACKAGE_FILE_MISSING` para todos los archivos enumerados en `SHA256SUMS.txt`.
- `TARGET_MATCH_NEW`, `TARGET_MATCH_BASELINE`, `TARGET_FILE_MISSING` y `TARGET_UNEXPECTED_DIFF` para los archivos runtime.
- `-BaselinePath` es opcional; cuando no se proporciona, las diferencias quedan como revisión y no se consideran incompatibilidad automática.

El manifiesto original de `deploy_voice_ia035` conserva sus 15 entradas y el paquete conserva 16 archivos.

### Salida y codificación

Todos los resultados usan una línea uniforme:

```text
CHECK=<nombre>; STATUS=<estado>; DETAIL=<detalle>
```

Esto evita que PowerShell oculte columnas por truncamiento. Los cinco scripts IA-03.6 están guardados en UTF-8 con BOM y pasan parseo de Windows PowerShell 5.1.

## Scripts revisados

- `diagnose-ec2-voice.ps1`: corregido.
- `prepare-ec2-backup.ps1`: ahora audita principales amplios mediante SID y solo acepta `python.exe` explícito; no resuelve wrappers como Python.
- `configure-voice-keys.ps1`: ahora audita ACL mediante SID y conserva entrada oculta.
- `rollback-ec2-voice.ps1`: restaura SDDL de backend y `.env`, verifica SHA-256 y no desinstala dependencias compartidas.
- `test-diagnose-ec2-voice.ps1`: harness local aislado.

## Pruebas locales

Resultado del harness: **21 pruebas aisladas aprobadas**.

Incluye evidencia de:

- no ejecución de `start_api.bat`;
- identificación de Python válido;
- SID y derechos ACL;
- paquete alterado y archivo faltante;
- target nuevo, baseline y archivos target faltantes;
- ffprobe no resuelto por configuración;
- ausencia de exposición de secretos;
- ausencia de modificaciones al backend y al paquete;
- revisión de respaldo, claves y rollback.

También se verificó parseo PowerShell 5.1 de los cinco scripts y ejecución local del diagnóstico contra rutas locales, worktree base y `127.0.0.1`.

## SHA-256

Script corregido solicitado:

```text
bdcf4b784df8a07cc2c6d9fd6c05d85171162a882343a6deff7d95a2cedf68a0  docs/ia03-6/diagnose-ec2-voice.ps1
```

SHA de scripts relacionados:

```text
a528d3d74f3ebb93bac46cf88c91ab0cb2777ce8c18e5125042fa94fa15ba307  docs/ia03-6/prepare-ec2-backup.ps1
c2370b51c8a5d0049e1378fae6106a01b7b230703092782ba682fbbaaa04c33e  docs/ia03-6/configure-voice-keys.ps1
35461f963c870af7a010c053922ec498f3119f9af74f4df03179a741b5c8a147  docs/ia03-6/rollback-ec2-voice.ps1
d49c6b50a775460191bb66ba0274604d793b78a44a7d957aa63de69052bc1d61  docs/ia03-6/test-diagnose-ec2-voice.ps1
```

## Transferencia y ejecución en EC2

Transferir sin renombrar:

1. El contenido completo de `deploy_voice_ia035` a `C:\deploy_voice_ia035`.
2. `diagnose-ec2-voice.ps1` y los demás scripts IA-03.6 a `C:\diagnostics\ia03-6`.
3. No transferir `.env` local ni claves.

Verificar el paquete mediante `SHA256SUMS.txt` y ejecutar el diagnóstico con la ruta real de Python:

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

Si no existe un baseline transferido, omitir `-BaselinePath`; el diagnóstico no inventará una comparación.

No ejecutar todavía el script de respaldo, configuración de claves, instalación ni rollback. Compartir el resultado real del diagnóstico antes de IA-03.7.

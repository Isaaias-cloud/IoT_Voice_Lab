# IA-03.6.5 — Integración definitiva compatible con producción y endurecimiento

Fecha de corte: 2026-12-08 (America/Mexico_City)

## Dictamen

**APTO CON OBSERVACIONES para preparación local; no apto todavía para producción.**

La integración local conserva la referencia productiva C y agrega únicamente `voice.router`. `demo_remote` no se registra, pero sus archivos y pruebas permanecen intactos. Se creó el paquete independiente `deploy_voice_ia0365`. No se accedió a AWS, RDS, GitHub remoto ni hardware; no se instalaron dependencias ni se usaron credenciales reales.

## 1. Integración de `main.py`

Referencia productiva verificada: `e43d8116cfc58ca128e4b8f79f9572dcc6d03b7c86fe0121bd58276862ec69b5`.

El backend local terminó con SHA-256 `de07a8b0519d490b5dfabeec1a1ad50e35dab1197770f096bbe72fd98a6a061c` y contiene únicamente estas adiciones respecto de la referencia:

```diff
     movimientos_config,
     me,
     owner_demos,
+    voice,
     vehiculos,
@@
 app.include_router(owner_demos.router)
 app.include_router(auth.router)
+app.include_router(voice.router)
```

Se conservaron redacción de credenciales, filtro de startup, CORS, middleware, health, health DB, REST y WSS. `demo_remote.py` y sus pruebas no fueron eliminados ni modificados; solo quedó fuera del registro de `main.py`.

## 2. Dependencias e inventario EC2

El inventario completo de rutas relativas, SHA-256 local y si se incluyen en el paquete está en [DEPENDENCY_INVENTORY.csv](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/Proyecto_carrito_backups/deploy_voice_ia0365/DEPENDENCY_INVENTORY.csv) y en [ia03-6-5-dependency-inventory.md](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6-5-dependency-inventory.md).

Archivos que deben compararse en EC2: `app/config.py`, `app/routers/voice.py`, todos los archivos de `app/voice_ai/`, `app/security.py`, `app/repositories/auth.py`, `app/services.py`, `app/log_redaction.py`, `app/database.py`, `app/schemas.py` y `requirements.txt`.

Comando de solo lectura:

```powershell
$backend = 'C:\python-apis'
$files = @(
  'app\config.py','app\routers\voice.py',
  'app\voice_ai\__init__.py','app\voice_ai\audio.py',
  'app\voice_ai\providers.py','app\voice_ai\rate_limit.py',
  'app\voice_ai\schemas.py','app\voice_ai\service.py',
  'app\security.py','app\repositories\auth.py',
  'app\services.py','app\log_redaction.py',
  'app\database.py','app\schemas.py','requirements.txt'
)
foreach ($relative in $files) {
  $path = Join-Path $backend $relative
  if (Test-Path -LiteralPath $path -PathType Leaf) {
    Write-Output "$relative`t$((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant())"
  } else { Write-Output "$relative`tMISSING" }
}
```

No `.env` ni valores de claves se solicitan con este comando.

## 3. Configuración transaccional de claves

[configure-voice-keys.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/configure-voice-keys.ps1) ahora:

- captura bytes y SDDL originales;
- exige que `.env` y `BackupRoot` no tengan Allow para SID amplios;
- crea un respaldo protegido antes de leer claves;
- conserva codificación y finales de línea;
- valida duplicados y preservación de variables antes de reemplazar;
- escribe el candidato en un temporal con el SDDL original;
- usa `File.Replace` con respaldo protegido del contenido anterior;
- verifica SHA-256, contenido y SDDL;
- restaura bytes y ACL exactos después de cualquier fallo posterior al reemplazo;
- no reinicia FastAPI.

El modo `-TestOnlyFakeKeys` solo funciona con `IA0365_TEST_MODE=1` y se usó únicamente en pruebas aisladas; no se usaron claves reales.

## 4. Respaldo y ACL

`prepare-ec2-backup.ps1` ahora rechaza `C:\backups` si tiene Allow amplio antes de copiar secretos, registra archivos reemplazados y ausentes, `.env`, `C:\python-apis.env` si existe, `pip-freeze.txt`, inventarios ACL/dependencias, tarea, OpenAPI y metadatos de rollback.

[harden-ec2-acl.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/harden-ec2-acl.ps1) trabaja en diagnóstico por defecto. Solo `-Apply` permite cambios y exige `-AclBackupPath` nuevo para guardar SDDL. No modifica recursivamente, no crea Deny y elimina únicamente Allow amplios de las rutas inventariadas. `-Restore` requiere `-Apply` y restaura SDDL exacto.

El acceso efectivo no se afirma automáticamente: la salida usa `effective=NOT_COMPUTED` y requiere validación independiente. SYSTEM, Administrators y el SID explícito de la tarea se conservan; Caddy solo se contempla si se proporciona su cuenta y ruta de logs.

## 5. Rollback

[rollback-ec2-voice.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/rollback-ec2-voice.ps1) valida que el respaldo y `secrets` no tengan Allow amplios, restaura únicamente archivos registrados por `backup-manifest.csv`, elimina solo archivos marcados `ABSENT_PREDEPLOY`, verifica hashes y SDDL, y no restaura ACL de respaldos nuevos.

La tarea queda detenida por defecto. Solo `-StartAfterRollback` permite iniciarla y consultar health/OpenAPI después; no se desinstalan dependencias compartidas.

## 6. FFprobe y `python-multipart`

Instalación prevista, no ejecutada:

```powershell
& $python -m pip install --no-deps --disable-pip-version-check python-multipart==0.0.34
& $python -c "import importlib.metadata as m; print(m.version('python-multipart'))"
```

Para un entorno sin Internet, transferir un wheel aprobado, verificar su SHA-256 y usar `--no-index --find-links`. FFprobe debe ser una distribución Windows x64 aprobada, preferentemente estática, verificada por SHA-256 antes y después de transferirla a `C:\tools\ffprobe\ffprobe.exe`. Se configura `VOICE_FFPROBE_PATH` con esa ruta; no se modifica PATH global. No se instaló nada.

## 7. Pruebas

| Prueba | Resultado |
|---|---|
| Parser Windows PowerShell 5.1 | 5 scripts, 0 errores |
| `.env` fallas antes/durante/después | PASS; bytes/SDDL restaurados |
| `.env` éxito con datos ficticios | PASS; claves ocultas |
| `WhatIf` de `.env` | PASS; sin modificación |
| Harness diagnóstico EC2 | 22/22 PASS |
| Harness ACL temporal | PASS; `ACL_DIAGNOSTIC_INERT=True` |
| Compilación Python en memoria | 74 archivos PASS |
| Voice Lab API | 12 PASS, 1 warning |
| JavaScript Voice Lab | 9/9 PASS |
| Sintaxis `app.js` | PASS |
| OpenAPI local | 51 rutas: 50 productivas + `POST /voice/interpret`; `demo_remote=False` |

La suite completa del backend no pudo concluir en este host: Python 3.14.7/Windows se bloqueó al crear el self-pipe de `asyncio.run` en el cuarto test de Voice AI. Se reprodujo con traceback en `socket.accept`; no fue una llamada de red ni de proveedor. La referencia anterior `c1d7a84` tenía 176 pruebas aprobadas, pero la suite completa debe repetirse en un entorno compatible antes del despliegue.

## 8. Paquete independiente

Ruta: `C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia0365`

- Archivos totales: 23.
- Entradas `SHA256SUMS.txt`: 22.
- Coincidencias locales: 22/22.
- SHA-256 de `SHA256SUMS.txt`: `7c348e729fced7c1402726a6c5e4609256ffbdd55b37a3a2976691e4b41c67b8`.
- `deploy_voice_ia035` permanece intacto; su manifiesto conserva SHA-256 `d1468efc258cad4d3f83e376fdce502747c9f689db66a8f3a357f00ebe61d291`.

Hashes de scripts incluidos:

```text
ab4e6262741d20b0a73ea22329f314d3cd41a691bfc35e3750ab3e6cb619d5d9  diagnose-ec2-voice.ps1
1eadbd13f31d1da9a1d03d5a348b2eeae448c20c7b0c30601f839f0da1115723  prepare-ec2-backup.ps1
dc3da929891efb9d4a0c5eeb6e2c8001f6cb84c35f51784ca9f1822d92685a54  configure-voice-keys.ps1
528918008a53b9626e4884d2902f9bbe523b83abc0e6f1ac3dc869bc01738977  harden-ec2-acl.ps1
f50ef212b7b8fce99bb3d9474d18eafd0a021c68404b209670df13bd08765862  rollback-ec2-voice.ps1
```

## 9. Commits y riesgos pendientes

- Backend local: `7c16fcd fix: align main router registration with production`.
- IoT Voice Lab: commit documental IA-03.6.5 pendiente de cierre.
- Pendiente: comparar dependencias en EC2, repetir suite backend en entorno compatible, validar acceso efectivo ACL y verificar FFprobe bajo la cuenta productiva.

La preparación local termina aquí. No se realizó ninguna modificación productiva.

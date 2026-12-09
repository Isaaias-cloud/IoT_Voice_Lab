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

## 7. Pruebas y comparación de commits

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

Dentro del sandbox, Python 3.14.7/Windows se bloqueó al crear el self-pipe de `asyncio.run` y el loopback devolvió `WinError 10013`. La misma sonda ejecutada fuera del sandbox pasó `asyncio.run`, creación/cierre de loop, `socket.socketpair`, loopback TCP y loopback asyncio en menos de 20 ms. La causa es la restricción de sockets locales del sandbox de Codex; no es una regresión de Voice Lab ni una política permanente de Windows.

Comparación de regresión:

- Baseline `2744336`: referencia histórica 166 aprobadas y 43 omitidas.
- Integración `c1d7a84`: referencia histórica 176 aprobadas y 43 omitidas.
- Candidato `7c16fcd`: **176 aprobadas, 43 omitidas, 2 warnings, 21.85 s** fuera del sandbox.
- Voice AI del backend principal: **10/10 PASS**.
- `demo_remote`: **6/6 PASS** como módulo/pruebas existentes; permanece deliberadamente sin registrar.

## 8. Inventario definitivo de dependencias

SHA-256 directo, variante LF y variante CRLF calculados sobre los archivos locales del candidato. Los archivos Voice y `requirements.txt` se referencian a `c1d7a84`; las dependencias internas preexistentes se referencian a `2744336`.

| Ruta | SHA directo | SHA LF | SHA CRLF | Commit | Motivo |
|---|---|---|---|---|---|
| `app/config.py` | `766b4b950afab7fdb8b96adec08232eec6e69bc2e7f21968d31daa4a62924222` | `766b4b950afab7fdb8b96adec08232eec6e69bc2e7f21968d31daa4a62924222` | `a3d63dc98eea8fc3c7f4727f66dc06c2f174a8ce5d573d2e79544271b50c9770` | `c1d7a84` | Configuración Voice/FFprobe |
| `app/routers/voice.py` | `01b78b42cfeba28615e7822330e7a9c53d0f36385b1afa6dcb0c0c5a32a8a580` | `01b78b42cfeba28615e7822330e7a9c53d0f36385b1afa6dcb0c0c5a32a8a580` | `62816ad1df677a2697128926f78d7ba317c729f8ca793c9147b6f53ceeceb084` | `c1d7a84` | Endpoint multipart y auth |
| `app/voice_ai/__init__.py` | `a974b6759acccf7753ea81926be55f13d3a0744fdde2db0165a1222feb608398` | `a974b6759acccf7753ea81926be55f13d3a0744fdde2db0165a1222feb608398` | `ef783d72a7b4715f7e77d54b533a3c1f918d6a0f3243ec5caff12fa52f2e902c` | `c1d7a84` | Paquete Voice AI |
| `app/voice_ai/audio.py` | `4468569b0f7c6ffa09ec1c0b4c846505ad94c6b43b45a02eb962f37cabc813c5` | `4468569b0f7c6ffa09ec1c0b4c846505ad94c6b43b45a02eb962f37cabc813c5` | `48e2950897a4eddb762d85a6f56c22489a7cddc2f2d1b6590300a33a9502a650` | `c1d7a84` | Validación de audio y FFprobe |
| `app/voice_ai/providers.py` | `a3d76c67f876d2943d05843ca1af9d9a440170348bd70138937a041d83aee591` | `a3d76c67f876d2943d05843ca1af9d9a440170348bd70138937a041d83aee591` | `f46cc20fee01d084df563214d53444770616cafe25af6464b33b67346147a558` | `c1d7a84` | Adaptadores Gemini/Groq |
| `app/voice_ai/rate_limit.py` | `6d87029e0b975fd8ea8a048070a3a4a21fe0c480cd6896d86664996d67c57de3` | `6d87029e0b975fd8ea8a048070a3a4a21fe0c480cd6896d86664996d67c57de3` | `f833e972df423c94a21a4a82753b4cabfde8368cb36061a75bb32f9ac206efdb` | `c1d7a84` | Límite de solicitudes |
| `app/voice_ai/schemas.py` | `dfdead405e0c3ccd574e5b7c47168b5694c0272875aade9106ac5b2f6cadb298` | `dfdead405e0c3ccd574e5b7c47168b5694c0272875aade9106ac5b2f6cadb298` | `30a6b84fc968d02b429d637c3c900ff3609cfc330aa58537fc74d56c44ecda48` | `c1d7a84` | Schemas Pydantic |
| `app/voice_ai/service.py` | `5ad2cfc8c12fb250bd3d517574e195a791b39aee78bb7deee974bb77c4aad41f` | `5ad2cfc8c12fb250bd3d517574e195a791b39aee78bb7deee974bb77c4aad41f` | `5522fcc8011da863ed1e7a653ae41779576042c6d11e0c44e3d80556861b99cc` | `c1d7a84` | Autorización y validación semántica |
| `app/security.py` | `a0cb91f9cf4d74c2a31d6d0eff0ad046869c463f50e5f33c3307964155a102c3` | `a0cb91f9cf4d74c2a31d6d0eff0ad046869c463f50e5f33c3307964155a102c3` | `5d509c35df6634deb6bcebe22c67ee11c22ba3581fdaa4e347924a8a8ff5be1b` | `2744336` | AuthContext y autorización |
| `app/repositories/auth.py` | `f2c0d9cce9b14e411b2a6e6ff233c2a40d9023ab584e5b17d41986005a2f8114` | `10c2d5207b12c2e866ada2b20f7de361bf05a9c2047253cd7a37648b0638d597` | `f2c0d9cce9b14e411b2a6e6ff233c2a40d9023ab584e5b17d41986005a2f8114` | `2744336` | Catálogo autorizado |
| `app/services.py` | `c204fa126071fa6ef02a99a0ec52920dc355fffe712f87613015cd97c5ffd724` | `c204fa126071fa6ef02a99a0ec52920dc355fffe712f87613015cd97c5ffd724` | `8ea55f9d9ae6ecb3c364ca912af1a56fb4c8d94485fa680c556e0215dbee202e` | `2744336` | Stored procedures |
| `app/log_redaction.py` | `a20bc0e266bf5ccb593f918232d1ad6c06ac8ba6b1136c771d3fec307a0638e7` | `a20bc0e266bf5ccb593f918232d1ad6c06ac8ba6b1136c771d3fec307a0638e7` | `f00e41ac1fa2c713a20d44a7875544797b81f7f75dc49ca743df5ec4ecb625e0` | `2744336` | Redacción de secretos |
| `app/database.py` | `1452b2f4ef126fd6b58b8795e47a7b8ef35814b26a1a74f97e1129b51c1d7252` | `d1362937537355eac63453cda6c1aa0d6bf3c64a44632f51034a2518b7a93f00` | `1452b2f4ef126fd6b58b8795e47a7b8ef35814b26a1a74f97e1129b51c1d7252` | `2744336` | Health DB y servicios |
| `app/schemas.py` | `20474d06f69be865da70e4ceb424e583b4517e215000a05206c771eb45789d2d` | `bf7d0e5f798304a981bb6cd8dff9e63390d7d64ca060a0cbe371fbf994ba1af8` | `20474d06f69be865da70e4ceb424e583b4517e215000a05206c771eb45789d2d` | `2744336` | Contratos compartidos |
| `requirements.txt` | `44488d713ad256ecf434f53c04801c451f48f8e89f3f400037058a77939ce06b` | `44488d713ad256ecf434f53c04801c451f48f8e89f3f400037058a77939ce06b` | `76ff441b3dab0e6f5523867ce0027f1f43a728d8f2baabb6753601ad542181fe` | `c1d7a84` | `python-multipart` |

El comando PowerShell 5.1 de lectura de la sección 2 verifica estos archivos sin leer `.env`.

## 9. Paquete independiente

Ruta: `C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia0365`

- Archivos totales: 23.
- Entradas `SHA256SUMS.txt`: 22.
- Coincidencias locales: 22/22.
- SHA-256 anterior del manifiesto antes de corregir codificación: `7c348e729fced7c1402726a6c5e4609256ffbdd55b37a3a2976691e4b41c67b8`.
- SHA-256 actual del manifiesto candidato: `980f40a1adf933069b2b54a9558d8d31364ad71229101b6d7ea21b796532851a`.
- Las 22 entradas actuales coinciden; el cambio se limitó a UTF-8 con BOM en dos scripts PowerShell para compatibilidad 5.1.
- `deploy_voice_ia035` permanece intacto; su manifiesto conserva SHA-256 `d1468efc258cad4d3f83e376fdce502747c9f689db66a8f3a357f00ebe61d291`.

Hashes de scripts incluidos:

```text
ab4e6262741d20b0a73ea22329f314d3cd41a691bfc35e3750ab3e6cb619d5d9  diagnose-ec2-voice.ps1
1eadbd13f31d1da9a1d03d5a348b2eeae448c20c7b0c30601f839f0da1115723  prepare-ec2-backup.ps1
184a13d52e628cb19e52445b75cc53208257386f3398a7290bac8f2fafefb1aa  configure-voice-keys.ps1
3d4e67b9bfb4866dcee2c9340e083f0c8aefa8f577a2264cdaa14bfd8a24e8ec  harden-ec2-acl.ps1
f50ef212b7b8fce99bb3d9474d18eafd0a021c68404b209670df13bd08765862  rollback-ec2-voice.ps1
```

## 10. Commits y riesgos pendientes

- Backend local: `7c16fcd fix: align main router registration with production`.
- IoT Voice Lab: commit IA-03.6.5 pendiente de cierre.
- La corrección BOM de los scripts es local y no funcional; sustituyó el hash esperado anterior del paquete.
- Pendiente: comparar dependencias en EC2, validar acceso efectivo ACL y verificar FFprobe bajo la cuenta productiva.

La preparación local termina aquí. No se realizó ninguna modificación productiva.

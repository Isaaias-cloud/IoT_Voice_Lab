# IA-03.6.7 — Correcciones puntuales de scripts de despliegue

Fecha de validación: 2026-12-08  
Voice Lab de referencia: `d75a2ff`  
Backend funcional de referencia: `7c16fcd` (sin cambios en esta fase)  
Paquete de entrada: `deploy_voice_ia0365`  
Manifiesto anterior conservado como referencia: `980f40a1adf933069b2b54a9558d8d31364ad71229101b6d7ea21b796532851a`

## Dictamen

APTO PARA REVISIÓN HUMANA PREVIA A PRODUCCIÓN, con observaciones. Las correcciones son locales y se limitaron a los cuatro scripts de operación y al manifiesto del paquete. No se accedió a AWS, RDS ni GitHub remoto; no se modificaron `.env` productivos, ACL reales, servicios, tareas programadas, dependencias, hardware ni código funcional del backend.

El candidato no queda liberado para ejecución automática: el acceso efectivo de una ACL sigue requiriendo validación con la cuenta productiva, y FFprobe, `python-multipart`, claves reales y la secuencia de despliegue siguen pendientes en EC2.

## Cambios exactos

### `harden-ec2-acl.ps1`

- Añade auditoría por SID para Everyone, Authenticated Users, BUILTIN Users, BUILTIN Guests y Anonymous Logon.
- Inventaría raíces y descendientes sensibles de `BackupRoot`, incluyendo `.env*`, secretos, tokens, credenciales, contraseñas y archivos de reemplazo.
- No considera segura una ACL solo por tener herencia desactivada; siempre informa `effective=NOT_COMPUTED` y `REQUIERE_REVISION`.
- Requiere un `AclBackupPath` nuevo, independiente, no reparseable y con padre ya protegido; nunca usa el `BackupRoot` inseguro como almacenamiento de la restauración.
- Aplica cambios únicamente a las rutas inventariadas, sin recursividad implícita, sin reglas Deny indiscriminadas y conservando permisos explícitos de SYSTEM, Administrators, la tarea y Caddy cuando fueron proporcionados.
- Usa `icacls` solo para la DACL durante Apply y una llamada nativa `SetNamedSecurityInfo` para restaurar la DACL desde el SDDL inventariado sin exigir privilegios SACL.
- Si Apply falla después de modificar una ruta, restaura inmediatamente las rutas ya modificadas y conserva el inventario protegido.

### `prepare-ec2-backup.ps1`

- Elimina el valor por defecto obsoleto `C:\deploy_voice_ia035`; `PackagePath` es obligatorio.
- Verifica `SHA256SUMS.txt`, rutas relativas, ausencia de reparse points y SHA-256 de cada archivo antes de crear el respaldo o copiar secretos.
- Solo acepta un `python.exe` verificable; nunca ejecuta BAT, CMD o PS1. Si la tarea apunta a un intermediario, lo lee como texto sin mostrarlo ni ejecutarlo.
- Protege el directorio de respaldo antes de escribir archivos y usa copias privadas para archivos sensibles.
- Separa inventarios ACL original y posterior, y genera `deployment-manifest.csv` para permitir rollback seguro de archivos nuevos.

### `configure-voice-keys.ps1`

- Añade `VOICE_FFPROBE_PATH=C:\tools\ffprobe\ffprobe.exe` sin modificar PATH global.
- Conserva BOM, codificación y finales de línea originales.
- Rechaza valores con CR, LF o NUL; conserva exactamente valores no relacionados.
- Calcula y verifica SHA-256 del candidato antes y después de `File.Replace`.
- Verifica SDDL y permisos de temporales, reemplazos y respaldos; los fallos posteriores al reemplazo restauran bytes y DACL originales.
- Mantiene la entrada de claves oculta y el modo de prueba falso únicamente bajo `IA0365_TEST_MODE=1`.

### `rollback-ec2-voice.ps1`

- Elimina toda re-registración de la tarea; el XML se conserva solo como referencia.
- Valida rutas relativas, duplicados, hashes de origen y estados del manifiesto antes de detener la tarea.
- No detiene ni inicia FastAPI_IoT sin `-AllowStopStart`; `-StartAfterRollback` requiere además esa autorización.
- Solo elimina un archivo `ABSENT_PREDEPLOY` si el hash actual coincide con `DeploySHA256`; un cambio de tercero produce error y no se borra.
- Restaura bytes mediante temporales y `File.Replace`, valida hashes, permite `-RestoreAcl` únicamente de forma explícita y conserva las ACL del respaldo protegido.
- Espera `/health`, `/health/db` y compara OpenAPI con límites de intentos; ante un fallo deja evidencia de que la tarea quedó detenida y no inicia automáticamente.

## Pruebas locales

Todas las pruebas se realizaron con directorios temporales y sin claves reales.

| Prueba | Resultado |
|---|---|
| Parser Windows PowerShell 5.1 de los cuatro scripts | 0 errores |
| `test-ia0367-scripts.ps1` — BAT/CMD/PS1 no ejecutados | PASS |
| Identificación de SIDs ACL | PASS |
| Apply ACL real en directorios temporales | PASS |
| Restore DACL/SDDL y bytes intactos | PASS |
| Fallo después de la primera ACL y rollback parcial | PASS |
| Paquete alterado detectado antes de copiar secretos | PASS |
| Archivo de paquete faltante detectado | PASS |
| No creación de respaldo ante manifiesto inválido | PASS |
| Suite previa `test-ia0365-local.ps1` | 5 PASS: tres fallos revertidos, éxito y WhatIf |
| `test-diagnose-ec2-voice.ps1` con baseline temporal 2744336 y paquete actualizado | 22 PASS |

La suite previa del backend definitivo permanece en `176 passed, 43 skipped, 2 warnings`; las pruebas unitarias Voice AI integradas fueron `10 passed`, y las seis pruebas de `demo_remote` siguen separadas y aprobadas sin registrar ese router. No se volvió a ejecutar el backend porque IA-03.6.7 no modifica código funcional.

## Integridad del paquete

- Archivos físicos: **23**.
- Entradas de `SHA256SUMS.txt`: **22**.
- Entradas coincidentes: **22/22**.
- SHA-256 final de `SHA256SUMS.txt`: `227009e6c8c007a50fef14f1abf3fb5f513482308754eceb79353e364f072d51`.
- El paquete conserva el tamaño lógico de 23 archivos; solo se reemplazaron los cuatro scripts autorizados y se regeneró el manifiesto.

Hashes finales de los scripts, todos UTF-8 con BOM y compatibles con Windows PowerShell 5.1:

| Archivo | SHA-256 |
|---|---|
| `harden-ec2-acl.ps1` | `bef972815daabd93cd21c0c0f29593576daa2b066cfdeebcbeefca57613fa74e` |
| `prepare-ec2-backup.ps1` | `983d937eb9ac95a70fce556e7043c80368d8089c71d114f59cb78bf453d5c079` |
| `configure-voice-keys.ps1` | `dc9cac1cb7ab6f8cccf5421d100548e9cee8e5832b048d82a5d8b0f1a5d43dfb` |
| `rollback-ec2-voice.ps1` | `beebda6c2447cc402b826dee68958291d3d0dc8eaecafc8ecc51a53ee4d683d9` |

## Archivos completos corregidos

- [harden-ec2-acl.ps1](./harden-ec2-acl.ps1)
- [prepare-ec2-backup.ps1](./prepare-ec2-backup.ps1)
- [configure-voice-keys.ps1](./configure-voice-keys.ps1)
- [rollback-ec2-voice.ps1](./rollback-ec2-voice.ps1)
- [test-ia0367-scripts.ps1](./test-ia0367-scripts.ps1)

## Secuencia propuesta para EC2 — no ejecutada

Ejecutar cada comando desde una consola PowerShell 5.1 elevada, con revisión humana y confirmación explícita. Las rutas son ejemplos exactos para el paquete autorizado; no se deben sustituir por rutas ambiguas.

```powershell
$Package = 'C:\deploy_voice_ia0365'
$Backend = 'C:\python-apis'
$BackupRoot = 'C:\backups'
$Python = 'C:\Users\Administrator\AppData\Local\Programs\Python\Python314\python.exe'
$Health = 'http://127.0.0.1:8000'
```

1. Transferir el directorio a una ubicación temporal fuera de `C:\python-apis`, verificar que contiene 23 archivos y comprobar el SHA-256 del manifiesto contra el valor anterior a la transferencia. No copiar `.env` ni claves al paquete.

2. Ejecutar primero solo diagnóstico:

```powershell
& "$Package\diagnose-ec2-voice.ps1" -BackendPath $Backend -PackagePath $Package -PythonPath $Python -TaskName FastAPI_IoT -HealthBaseUrl $Health
```

3. Preparar el respaldo, con confirmación interactiva y el paquete explícito:

```powershell
& "$Package\prepare-ec2-backup.ps1" -BackendPath $Backend -BackupRoot $BackupRoot -PackagePath $Package -PythonPath $Python -TaskName FastAPI_IoT -HealthBaseUrl $Health -Confirm
```

4. Crear y auditar previamente el padre independiente de ACL; debe quedar protegido para SYSTEM, Administrators y la cuenta operativa antes de usarlo:

```powershell
$AclParent = 'C:\acl-backups'
New-Item -ItemType Directory -Path $AclParent -Force
icacls.exe $AclParent /inheritance:r
icacls.exe $AclParent /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F'
```

5. Ejecutar `harden-ec2-acl.ps1` en diagnóstico. Solo si el inventario fue revisado y autorizado, repetir con una ruta nueva, por ejemplo `C:\acl-backups\FastAPI_IoT_acl_YYYYMMDD_HHMMSS`, `-Apply` y `-Confirm`.

6. Ejecutar `configure-voice-keys.ps1` de forma interactiva, sin `-TestOnlyFakeKeys`. El script solicitará las dos claves sin imprimirlas. No reinicia FastAPI_IoT.

7. Rollback, si fuese necesario, exige identificar el respaldo exacto y usar `-AllowStopStart`; `-RestoreAcl` debe ser una decisión separada. Sin `-StartAfterRollback`, el servicio queda detenido para revisión.

## Riesgos pendientes y límites

- `effective=NOT_COMPUTED` no es una aprobación de acceso efectivo. Debe validarse con una cuenta de prueba y la identidad real de la tarea/Caddy.
- `python-multipart` sigue ausente en producción; no se instaló nada.
- FFprobe sigue sin instalarse ni validarse en EC2. La ruta propuesta es `C:\tools\ffprobe\ffprobe.exe`; debe verificarse el binario y sus DLL antes de uso real.
- No se realizaron solicitudes a Gemini/Groq ni se utilizaron API keys reales.
- La tarea productiva no debe reiniciarse hasta que el respaldo, OpenAPI y hashes hayan sido verificados.

## Estado de autorización

La fase queda detenida antes de producción. No se ejecutó ningún comando de transferencia, configuración de claves, Apply ACL, reinicio, rollback productivo, acceso AWS/RDS, publicación remota ni conexión de hardware.

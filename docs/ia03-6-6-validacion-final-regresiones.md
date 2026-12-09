# IA-03.6.6 — Validación final y liberación del candidato

Fecha de corte: 2026-12-08 (America/Mexico_City)

## Dictamen final

**APTO CON OBSERVACIONES como candidato local liberado; detenido antes de producción.**

El candidato `7c16fcd` pasó la suite backend completa fuera del sandbox y conserva los contratos productivos. No se autoriza todavía EC2: faltan la comparación de dependencias y la validación de ACL efectiva en el entorno productivo.

## 1. Causa del bloqueo `asyncio`

La sonda aislada [ia03-6-6-asyncio-probe.py](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6-6-asyncio-probe.py) se ejecutó en procesos separados con timeout.

Dentro del sandbox de Codex, en baseline `2744336`, integración `c1d7a84` y candidato `7c16fcd`:

- `asyncio.run`: timeout de 4 s.
- `asyncio.new_event_loop`: timeout de 4 s.
- `socket.socketpair`: timeout de 4 s.
- loopback TCP: `PermissionError [WinError 10013]`.
- loopback asyncio: timeout de 4 s.

Fuera del sandbox, con el mismo Python 3.14.7 y la misma sonda, las cinco pruebas pasaron:

- `asyncio.run`: 1.4 ms.
- creación/cierre `ProactorEventLoop`: 2.7 ms.
- `socket.socketpair`: 1.7 ms.
- loopback TCP: 18.6 ms.
- loopback asyncio: 5.5 ms.

Conclusión: el bloqueo pertenece a la restricción de sockets locales del sandbox de Codex. No se observó regresión de Voice Lab, problema del event loop de Windows ni necesidad de desactivar firewall/antivirus.

## 2. Regresión completa

| Referencia | Resultado |
|---|---|
| Baseline `2744336` | 166 aprobadas, 43 omitidas — referencia histórica |
| Integración `c1d7a84` | 176 aprobadas, 43 omitidas — referencia histórica |
| Candidato `7c16fcd` | **176 aprobadas, 43 omitidas, 2 warnings, 21.85 s** |
| `tests/test_voice_ai_unit.py` | **10/10 PASS** |
| `tests/test_cv072b_remote_demo.py` | **6/6 PASS**; módulo existente, deliberadamente no registrado |
| Voice Lab API auxiliar | 12/12 PASS |
| Voice Lab JavaScript | 9/9 PASS |

No se eliminaron pruebas ni se alteraron expectativas.

## 3. Contratos OpenAPI y WSS

La comparación ejecutó la referencia local equivalente a `production_reference/main.py` contra el candidato:

- Referencia productiva: 50 rutas.
- Candidato: 51 rutas.
- Añadida: únicamente `POST /voice/interpret`.
- Eliminadas: ninguna.
- Diferencias de métodos en rutas comunes: ninguna.
- Contratos de rutas comunes: exactos.
- Esquemas de seguridad: iguales.
- `demo_remote`: ausente del registro.
- WebSocket `hardware_ws`: conservado.
- `/health` y `/health/db`: conservados.

## 4. Inventario productivo

El inventario definitivo con SHA directo, variantes LF/CRLF, commit de referencia y motivo está en la sección 8 del [informe IA-03.6.5](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6-5-integracion-definitiva-segura.md) y en [DEPENDENCY_INVENTORY.csv](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/Proyecto_carrito_backups/deploy_voice_ia0365/DEPENDENCY_INVENTORY.csv).

Archivos a verificar en EC2: `app/config.py`, `app/routers/voice.py`, `app/voice_ai/*`, `app/security.py`, `app/repositories/auth.py`, `app/services.py`, `app/log_redaction.py`, `app/database.py`, `app/schemas.py` y `requirements.txt`. No se incluyen `.env` ni credenciales.

El comando PowerShell 5.1 de solo lectura se encuentra en la sección 2 del informe IA-03.6.5.

## 5. Auditoría de scripts

Los cuatro scripts completos son:

- [prepare-ec2-backup.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/prepare-ec2-backup.ps1) — `1eadbd13f31d1da9a1d03d5a348b2eeae448c20c7b0c30601f839f0da1115723`.
- [configure-voice-keys.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/configure-voice-keys.ps1) — `184a13d52e628cb19e52445b75cc53208257386f3398a7290bac8f2fafefb1aa`.
- [harden-ec2-acl.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/harden-ec2-acl.ps1) — `3d4e67b9bfb4866dcee2c9340e083f0c8aefa8f577a2264cdaa14bfd8a24e8ec`.
- [rollback-ec2-voice.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/rollback-ec2-voice.ps1) — `f50ef212b7b8fce99bb3d9474d18eafd0a021c68404b209670df13bd08765862`.

Todos pasan PowerShell 5.1. Los scripts preservan SDDL/bytes, protegen respaldos antes de secretos, usan SID, requieren `-Apply` para ACL, no agregan Deny indiscriminado, no reinician automáticamente y no muestran claves. `configure-voice-keys.ps1` y `harden-ec2-acl.ps1` se corrigieron a UTF-8 con BOM para evitar mojibake en PowerShell 5.1; no cambió su lógica.

## 6. Integridad del candidato

Paquete: `C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia0365`

- Archivos: 23.
- Entradas del manifiesto: 22.
- Coincidencias: 22/22.
- SHA-256 actual de `SHA256SUMS.txt`: `980f40a1adf933069b2b54a9558d8d31364ad71229101b6d7ea21b796532851a`.
- SHA anterior `7c348e729fced7c1402726a6c5e4609256ffbdd55b37a3a2976691e4b41c67b8`: corresponde al paquete antes de la corrección BOM y queda supersedido.
- `deploy_voice_ia035` no fue modificado.

## 7. Riesgos pendientes

- Comparar los hashes del inventario con EC2.
- Confirmar acceso efectivo ACL bajo la cuenta real de `FastAPI_IoT` y Caddy.
- Verificar FFprobe bajo la cuenta productiva.
- Instalar `python-multipart==0.0.34 --no-deps` solo tras autorización independiente.
- Configurar `.env`, reiniciar FastAPI y desplegar únicamente en una fase posterior autorizada.

No se accedió a AWS/RDS/GitHub, no se usaron API Keys y no se enviaron comandos al hardware.

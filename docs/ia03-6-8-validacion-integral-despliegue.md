# IA-03.6.8 — Validación integral del candidato de despliegue

Fecha de validación: 2026-12-08  
Backend de referencia: `7c16fcd`  
Voice Lab de referencia: `977ac58`  
Paquete de referencia IA-03.6.7: `deploy_voice_ia0365`  
Paquete generado: `deploy_voice_ia0368`

## Dictamen

**APTO PARA REVISIÓN MANUAL PREVIA AL DESPLIEGUE; NO DESPLEGADO.**

El candidato superó la validación integrada local. No se modificó código funcional del backend, no se accedió a AWS/RDS/GitHub, no se usaron API keys reales, no se reiniciaron servicios productivos y no se tocaron ACL ni `.env` reales.

La liberación queda condicionada a confirmar en EC2, antes de copiar archivos, que `python-multipart` y FFprobe están disponibles o que se autoriza su instalación/configuración controlada. El diagnóstico recibido indicó que ambos puntos siguen pendientes en producción.

## Cambios exactos realizados

Solo se modificaron los cuatro scripts operativos y se añadió un arnés local de prueba:

- [prepare-ec2-backup.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/prepare-ec2-backup.ps1): exige la huella del manifiesto, valida cada archivo sin seguir reanálisis, resuelve exclusivamente `python.exe`, protege respaldos y conserva todas las rutas ACL únicas, incluyendo `.env.example` sin perder el punto inicial.
- [harden-ec2-acl.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/harden-ec2-acl.ps1): audita por SID, inventaría descendientes, aplica solo a raíces controladas, incluye el archivo legacy de entorno, evita `Deny` indiscriminado y revierte también un fallo ocurrido durante la primera ruta aplicada.
- [configure-voice-keys.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/configure-voice-keys.ps1): valida Python y FFprobe antes de tocar `.env`, interpreta el candidato con `python-dotenv`, no muestra secretos y restaura DACL/propietario mediante la API nativa cuando el reemplazo falla.
- [rollback-ec2-voice.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/rollback-ec2-voice.ps1): valida filtros y hashes explícitos, usa reemplazo atómico con respaldo temporal válido, restaura ACL verificadas y emite `RECOVERY_REQUIRED` si el servicio se inicia pero no pasa health/OpenAPI.
- [test-ia0368-integral.ps1](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6/test-ia0368-integral.ps1): arnés aislado bajo `%TEMP%`; crea una tarea programada y un servidor HTTP temporales y elimina el árbol al terminar.

No se modificaron `app/`, `requirements.txt`, Vision Lab, Motion Lab, contratos REST existentes ni WebSocket.

## Huellas SHA-256 de los scripts finales

| Archivo | Bytes | SHA-256 |
|---|---:|---|
| `prepare-ec2-backup.ps1` | 16576 | `1e76561a181ad931013e4fe416fb6b162826133de4f7cda41be0c9d5955c23df` |
| `configure-voice-keys.ps1` | 17899 | `bedcb101c281b2bdd5b0c7f63444c69f1b72eec6cbe78e68c394173ea5cc8a07` |
| `harden-ec2-acl.ps1` | 17185 | `ced20298bf858191bcb01d58f0be5d339b9d7be1b694eba273810982929c5583` |
| `rollback-ec2-voice.ps1` | 16814 | `84d09bad1423490c8251466993a4b1aa8a918718aee8216564fcb4338b3db286` |

Los cuatro archivos completos se entregan en las rutas enlazadas y dentro del paquete independiente.

## Paquete independiente

Ruta local: `C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia0368`  
Archivos: **23**  
Entradas en `SHA256SUMS.txt`: **22**  
Resultado de verificación: **22/22, PACKAGE_MATCH**  
SHA-256 de `SHA256SUMS.txt`:

`4b79e27f6ef80e8976b203d5dbb1670427e77fdc73ba6790e69b4cb6fc672ee4`

El paquete IA03.6.7 quedó preservado como referencia. Su manifiesto conservó la huella conocida `227009e6c8c007a50fef14f1abf3fb5f513482308754eceb79353e364f072d51`.

## Pruebas del backend y Voice Lab

- Suite completa del backend: **176 passed, 43 skipped, 2 warnings** en 17.93 s.
- Pruebas unitarias Voice AI integradas en el backend: **10 passed**.
- Pruebas del servicio auxiliar Voice Lab, ejecutadas con `PYTHONPATH=voice-api`: **12 passed**.
- Las omisiones relacionadas con `demo_remote` permanecen separadas y deliberadas; no se reintrodujo ese router.
- Los dos warnings son `StarletteDeprecationWarning` preexistentes en `tests/test_phase2_unit.py`.

La comparación de contratos ya validada para el candidato conserva las 50 rutas originales y añade únicamente `POST /voice/interpret`, para un total de 51. No se eliminó ni cambió ningún método existente, autenticación, WebSocket o contrato REST.

## Prueba integrada aislada

El arnés ejecutó el flujo conjunto con una tarea programada temporal y un servidor HTTP local bajo `%TEMP%`. No usó `FastAPI_IoT`, AWS ni archivos productivos.

| Caso | Resultado |
|---|---|
| Endurecimiento ACL inicial | PASS |
| Respaldo protegido y manifiesto | PASS |
| FFprobe ausente | EXPECTED_FAILURE; `.env` sin cambios |
| Configuración con claves ficticias | PASS; no hubo secretos en salida |
| Archivo nuevo modificado por tercero | EXPECTED_FAILURE; tarea no detenida |
| Respaldo corrupto | EXPECTED_FAILURE; tarea no detenida |
| Manifiesto de respaldo alterado | EXPECTED_FAILURE; tarea no detenida |
| `pip-freeze.txt` alterado | EXPECTED_FAILURE; tarea no detenida |
| Rollback completo con health, health DB, OpenAPI y ACL | PASS |
| OpenAPI diferente después de iniciar | EXPECTED_FAILURE; `RECOVERY_REQUIRED` |
| Health inválido después de iniciar | EXPECTED_FAILURE |
| Fallo ACL después de desactivar herencia | EXPECTED_FAILURE; restauración PASS |
| Fallo ACL después de la primera aplicación | EXPECTED_FAILURE; restauración PASS |

Resultado global del arnés: **`INTEGRATED_RESULT=PASS`**.

## Comandos de verificación local

Suite backend:

```powershell
python -m pytest -q
python -m pytest -q tests/test_voice_ai_unit.py
```

Voice Lab auxiliar:

```powershell
$env:PYTHONPATH = (Join-Path (Get-Location) 'voice-api')
python -m pytest -q voice-api/tests
```

Validación integrada:

```powershell
& 'C:\Users\agapo\Documents\Tec\Semestre 9\IoT\IoT_Voice_Lab\docs\ia03-6\test-ia0368-integral.ps1' `
  -PackagePath 'C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\deploy_voice_ia0368' `
  -ManifestSha256 '4b79e27f6ef80e8976b203d5dbb1670427e77fdc73ba6790e69b4cb6fc672ee4'
```

## Secuencia EC2 pendiente, solo después de autorización

Esta fase no ejecutó la secuencia. El orden previsto es:

1. Transferir el directorio `deploy_voice_ia0368` y verificar `SHA256SUMS.txt` con la huella anterior.
2. Transferir los cuatro scripts y verificar sus SHA-256.
3. Ejecutar diagnóstico de solo lectura y confirmar Python, `python-multipart`, FFprobe, espacio y OpenAPI.
4. Ejecutar `harden-ec2-acl.ps1` con una ruta nueva de inventario ACL.
5. Ejecutar `prepare-ec2-backup.ps1` con `-ManifestSha256` y `-PythonPath` apuntando al `python.exe` verificado.
6. Instalar/copiar únicamente el contenido autorizado del paquete, sin reemplazar `app/schemas.py` productivo.
7. Configurar claves solo con el procedimiento autorizado y validar antes de reiniciar.
8. Ejecutar pruebas HTTP/OpenAPI y decidir el reinicio manual de la tarea.

No ejecutar `start_api.bat`, no registrar una tarea nueva, no editar `.env` fuera de `configure-voice-keys.ps1`, no cambiar PATH global y no aplicar ACL recursivas sin inventario.

## Riesgos pendientes

- Producción reportó FFprobe ausente; esta validación solo verificó el rechazo seguro y el contrato de ejecutabilidad. Debe instalarse una distribución confiable de FFprobe x64 y verificarse su SHA-256 antes del despliegue.
- Producción reportó `python-multipart` ausente; no se instaló ni se modificó `requirements.txt` en esta fase.
- Debe confirmarse que la cuenta que ejecuta la configuración tiene escritura administrativa efectiva mientras la cuenta de FastAPI conserva solo los permisos de ejecución previstos.
- El acceso efectivo de ACL no se calcula automáticamente; el diagnóstico sigue marcándolo como `NOT_COMPUTED`/`REQUIERE_REVISION` cuando corresponde.

## Restricciones observadas

No hubo acceso AWS, RDS, GitHub remoto ni hardware. No se realizaron solicitudes a Gemini/Groq. No se modificaron servicios, tareas, Caddy, `.env` o ACL productivas.

## Commit local

Commit local con mensaje `IA-03.6.8 validate deployment scripts integrally`; incluye los cuatro scripts corregidos, el arnés de prueba y este informe. El hash final se entrega en el historial local. No se publicó ni se envió a ningún remoto.

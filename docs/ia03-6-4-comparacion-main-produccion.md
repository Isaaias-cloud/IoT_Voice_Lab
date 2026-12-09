# IA-03.6.4 — Comparación controlada de `main.py` productivo

Fecha de corte: 2026-12-08 (America/Mexico_City)

## Estado y alcance

Se revisó localmente la copia productiva obtenida de EC2. No se accedió a AWS, RDS ni GitHub remoto. No se modificaron el backend funcional, el paquete, `.env`, ACL, servicios o tareas programadas. La propuesta de integración y la corrección ACL quedan sin aplicar.

## 1. Integridad y codificación

| Versión | Ruta | SHA-256 | Bytes | Codificación observada |
|---|---|---|---:|---|
| A — baseline `2744336` | checkout local `app/main.py` | `e28beda5bfff17aa95b2fc37ae0a9217202bbf02b9b543551cd6010cfe44a104` | 4062 | UTF-8 sin BOM, CRLF |
| B — actualizado `c1d7a84` | backend local `app/main.py` | `d9f87877108f3e5c21ca3154bcbb3032fdc079bb3e6f34f05d6c061bf75b8116` | 3990 | UTF-8 sin BOM, LF |
| C — productivo | `C:\Users\agapo\Documents\Tec\Semestre 9\IoT\Proyecto_carrito_backups\production_reference\main.py` | `e43d8116cfc58ca128e4b8f79f9572dcc6d03b7c86fe0121bd58276862ec69b5` | 3890 | UTF-8 sin BOM, LF |

La huella de C coincide exactamente con la esperada. Las diferencias de finales de línea no explican la divergencia funcional: al comparar con LF normalizado, C sigue omitiendo dos registros respecto de A y cuatro líneas respecto de B.

## 2. Diferencias línea por línea

El diff normalizado A→C contiene únicamente:

```diff
 from app.routers import (
     auth,
     comandos,
     demo_execution,
-    demo_remote,
     demos,
     estado,
     hardware_ws,
     guest,
     movimientos,
     movimientos_config,
     me,
     owner_demos,
     vehiculos,
 )

 app.include_router(movimientos.router)
 app.include_router(movimientos_config.router)
 app.include_router(demos.router)
 app.include_router(demo_execution.router)
-app.include_router(demo_remote.router)
 app.include_router(hardware_ws.router)
 app.include_router(guest.router)
```

El diff normalizado B→C contiene esas dos omisiones de `demo_remote` y además:

```diff
     movimientos_config,
     me,
     owner_demos,
-    voice,
     vehiculos,
 )
 ...
 app.include_router(owner_demos.router)
 app.include_router(auth.router)
-app.include_router(voice.router)
```

No hay diferencias en CORS, redacción de logs, middleware, excepciones, eventos de startup, health, health DB ni registro del WebSocket `hardware_ws`. C conserva:

- `instalar_redaccion()` antes de crear la aplicación;
- reinstalación del filtro en `app.router.on_startup`;
- el mismo `CORSMiddleware`, orígenes, métodos, headers y `allow_credentials=False`;
- las mismas respuestas `/`, `/health` y `/health/db`;
- los mismos routers REST y WSS, excepto que no registra `demo_remote`.

La ausencia de `demo_remote` es un cambio funcional productivo. No debe reintroducirse automáticamente. La copia C no expone actualmente `/vehiculos/{id_vehiculo}/demo-remota/comando`; conservar ese comportamiento requiere mantener C como base.

## 3. Diff propuesto de integración

La integración mínima parte de C y agrega únicamente `/voice/interpret`. No agrega `demo_remote` ni altera CORS, middleware, health, excepciones o WebSocket:

```diff
--- a/app/main.py  (C productivo, e43d8116...)
+++ b/app/main.py  (propuesta no aplicada)
@@
     movimientos_config,
     me,
     owner_demos,
+    voice,
     vehiculos,
 )
@@
 app.include_router(owner_demos.router)
 app.include_router(auth.router)
+app.include_router(voice.router)
```

Este diff se guardó sin aplicarlo en [ia03-6-4-main-integration-propuesta.patch](C:/Users/agapo/Documents/Tec/Semestre%209/IoT/IoT_Voice_Lab/docs/ia03-6-4-main-integration-propuesta.patch).

## 4. Archivos que deben compararse antes de integrar

La integración no depende solamente de `main.py`. Antes de autorizarla se deben obtener huellas o copias productivas controladas, sin mostrar valores de secretos, de:

- `app/config.py`: las variables `GEMINI_*`, `GROQ_*`, límites, timeout, rate limit y `VOICE_FFPROBE_PATH` deben existir sin duplicados.
- `app/routers/voice.py`: dependencia de `Form`, `File`, `UploadFile`, autenticación, rate limit y control de concurrencia.
- `app/voice_ai/__init__.py`, `audio.py`, `providers.py`, `rate_limit.py`, `schemas.py` y `service.py`.
- `app/security.py`, `app/repositories/auth.py` y `app/services.py`, porque `voice.py`/`service.py` reutilizan autenticación, autorización y catálogo de comandos.
- `requirements.txt`: debe incluir `python-multipart>=0.0.9,<1`; la versión prevista es `0.0.34` sin dependencias transitivas.
- `.env` únicamente mediante inventario de nombres, presencia, vacío/duplicado y permisos; nunca mediante lectura o copia de valores en este diagnóstico.

El paquete local contiene estos archivos, pero la existencia local no demuestra que estén presentes en producción. La copia productiva recibida solo permite verificar `main.py`.

## 5. Revisión de `configure-voice-keys.ps1`

El script actual:

1. Rechaza un `.env` con reglas Allow para los SID amplios auditados.
2. Lee bytes y codificación originales.
3. Actualiza el archivo **en el mismo path** mediante `[IO.File]::WriteAllText`; no usa archivo temporal ni reemplazo atómico.
4. Comprueba que el SDDL no haya cambiado y solo en ese caso de cambio de ACL restaura bytes y ACL originales.
5. Verifica que cada variable aparezca exactamente una vez sin imprimir sus valores.
6. Con `-WhatIf` no llega a escribir.

Hallazgo: si la escritura termina pero falla una verificación posterior distinta del cambio de SDDL, el `catch` vuelve a lanzar la excepción sin restaurar automáticamente el contenido anterior. Por ello, el script no debe ejecutarse todavía; requiere un procedimiento transaccional aprobado con respaldo, archivo temporal en el mismo directorio, verificación y restauración ante cualquier fallo. No se modificó el script.

Además, `prepare-ec2-backup.ps1` solo maneja `C:\python-apis\.env`; el inventario informado también contiene `C:\python-apis.env`, que debe auditarse por separado si existe.

## 6. Propuesta reversible de ACL

La auditoría reporta acceso de `BUILTIN Users` (`S-1-5-32-545`) con:

- `ReadAndExecute` sobre `C:\python-apis.env` y sobre el `.env` del respaldo;
- `ReadAndExecute`, `AppendData` y `CreateFiles` sobre `C:\python-apis` y `C:\backups`.

Esto requiere revisión. La herencia desactivada por sí sola no demuestra seguridad. La propuesta es:

| Ubicación | SYSTEM / Administrators | Cuenta exacta de `FastAPI_IoT` | Usuarios amplios | Caddy |
|---|---|---|---|---|
| `.env` productivo | conservar control total | solo lectura durante runtime; escritura solo para mantenimiento autorizado | eliminar Allow innecesario | sin acceso |
| `C:\python-apis` | conservar control total | lectura/ejecución; escritura solo en un directorio de logs dedicado si se demuestra necesaria | eliminar lectura/escritura/creación | sin acceso al código o secretos |
| `C:\backups` | conservar control total | sin acceso salvo evidencia operacional | eliminar Allow amplio | sin acceso |
| `.env` de respaldos | conservar control total | sin acceso salvo necesidad explícita | eliminar Allow amplio | sin acceso |
| logs dedicados | conservar control total | Append/Create únicamente si FastAPI lo necesita | eliminar lectura y creación amplia | conservar solo su cuenta si escribe esos logs |

La cuenta debe obtenerse del principal real de la tarea `FastAPI_IoT`, no inferirse solo por el nombre `Administrator`; el `RunLevel Limited` no cambia la necesidad de preservar su SID de lectura. La identidad del servicio Caddy debe inventariarse y conservarse únicamente en sus propios directorios.

Procedimiento propuesto, no ejecutado:

1. Inventariar primero propietario, SDDL, reglas Allow/Deny, SID, derechos, herencia y flags de cada ruta; incluir todos los `.env` de respaldos y directorios de logs, sin leer contenidos.
2. Exportar el SDDL individual de cada objeto y guardar el inventario en un destino protegido distinto del objeto auditado.
3. Resolver el SID de la tarea y de Caddy desde sus configuraciones reales.
4. Diseñar ACL explícitas por objeto. Si una regla heredada amplia debe eliminarse, desactivar herencia solo en ese objeto, conservar las reglas aprobadas y eliminar únicamente los Allow amplios; no usar Deny indiscriminadamente.
5. No cambiar recursivamente `C:\python-apis` ni `C:\backups` sin inventario y aprobación de cada clase de archivo. Los `.env`, respaldos, logs y código deben tratarse con reglas distintas.
6. Validar lectura/ejecución para la tarea, ausencia de lectura para Users/Caddy sobre secretos, creación de logs solo donde corresponda y funcionamiento del proxy sin acceso a `.env`.
7. Restaurar el SDDL exacto si cualquier prueba falla.

El rollback actual restaura SDDL de `C:\python-apis` y `C:\python-apis\.env`, pero no cubre automáticamente `C:\python-apis.env`, `C:\backups`, los `.env` de respaldos ni todos los directorios de logs. Para una corrección ACL completa se requiere ampliar primero el inventario y el conjunto de restauración; no se debe ejecutar el rollback existente como si cubriera esos objetos.

## 7. Validaciones previas a una futura autorización

- Confirmar que la huella de C sigue siendo `e43d8116...ec69b5`.
- Confirmar que solo el diff propuesto de dos líneas se aplicaría sobre C.
- Comparar las dependencias listadas en la sección 4 contra producción.
- Confirmar que `python-multipart` está instalado antes de exponer formularios.
- Confirmar ffprobe bajo la cuenta de la tarea si se habilita audio.
- Generar OpenAPI antes/después: las rutas existentes deben conservarse y debe aparecer exactamente `POST /voice/interpret`.
- Ejecutar pruebas aisladas sin llamadas reales a Gemini/Groq y sin hardware.
- Validar `/health`, `/health/db`, REST existente y WSS existente.
- Validar ACL mediante SID y acceso efectivo; una simple lectura de `Get-Acl` debe clasificarse como `REQUIERE_REVISION` si no calcula acceso efectivo.

## Resultado

La comparación C está íntegra y controlada. La integración mínima está definida, pero no aplicada. La ACL actual requiere un plan reversible más amplio y la corrección de la escritura no transaccional de `configure-voice-keys.ps1` antes de cualquier despliegue.

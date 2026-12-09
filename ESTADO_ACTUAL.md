# Estado actual — IoT Voice Lab

Fecha de corte: 2026-12-08 (America/Mexico_City)

## IA-01 — Diagnóstico y arquitectura

**Completada parcialmente.** Se revisó en modo lectura el backend local de `Proyecto_carrito/python-apis`, los clientes de IoT Motion Lab y la documentación de IoT Vision Lab/Motion Lab. El workspace Voice Lab estaba vacío. El endpoint remoto `openapi.json` no pudo resolverse por DNS desde el entorno; por eso la validación de producción queda pendiente y las rutas verificadas se basan en el código fuente local.

Contratos relevantes verificados localmente:

- `POST /auth/login` → `access_token`, `refresh_token`, `token_type`, `expires_in`.
- `POST /auth/refresh` y `POST /auth/logout`.
- `GET /auth/me`, `GET /me/vehiculos`.
- `GET /comandos/vehiculo/{id_vehiculo}`.
- `GET /estado/vehiculo/{id_vehiculo}` y `GET /vehiculos/{id_vehiculo}/historial`.
- `POST /vehiculos/{id_vehiculo}/comando` con `id_comando`, `conectado`, `origen`, `id_ejecucion` opcional.
- WSS `/ws/vehiculo/{id_vehiculo}?token=ACCESS_TOKEN`.

Documentación oficial consultada para la implementación: Google GenAI (`google-genai`, audio y structured output) y Groq Speech-to-Text/Structured Outputs. Los modelos y cuotas se mantienen configurables; no se afirma disponibilidad gratuita permanente.

## IA-02 — Implementación local

**Implementada.** Incluye frontend estático, servicio auxiliar FastAPI, adaptadores de proveedores, validación independiente, simulación, cliente REST/WSS y documentación.

## IA-03 — Activación por voz e interpretación semántica

**Implementada localmente y preparada para despliegue.** Se agregó `wake-word-manager.js`, palabra completa CARRITO, estados de escucha, fallback manual, entrada textual autenticada, relaciones semánticas, modalidad de confirmación manual y control directo opcional. El backend exige CARRITO y exactamente una modalidad de entrada.

La detección del navegador puede depender de un servicio externo de SpeechRecognition; no se envía audio ambiental a Gemini/Groq. La compatibilidad real en Chrome Android/iOS y las pruebas con claves reales siguen pendientes.

## IA-03 — Validación real y despliegue

**PENDIENTE / NO REALIZADA.** Faltan claves configuradas por el usuario, DNS accesible, autorización para escrituras y autorización explícita para EC2/Caddy. No se conectó hardware.

La implementación local IA-03.5 quedó preparada, pero no se considera despliegue ni validación real de producción.

## IA-04 — Publicación y cierre

**Completada con observaciones.** El commit de publicación `cb74b11` fue enviado a `origin/main` sin force push. GitHub Pages responde HTTP 200 en `https://isaaias-cloud.github.io/IoT_Voice_Lab/` y sirven HTML, CSS, JavaScript y favicon. El backend principal no fue modificado desde esta workspace; sus correcciones verificadas quedan en `docs/ia04-backend-production-sync.patch` para aplicación controlada en el repositorio externo.

## IA-03.4 — Integración simplificada

**Diagnóstico y propuesta completados; implementación bloqueada por alcance.** Se confirmó que el backend principal puede alojar `/voice/interpret` en el puerto 8000 sin segundo servicio ni cambios de Caddy. Se documentaron archivos, contrato, dependencia `python-multipart`, estrategia REST sin SDK adicional, pruebas, despliegue y rollback en `docs/ia03-4-integracion-backend-existente.md`.

No se modificó `Proyecto_carrito/python-apis`, no se leyó `.env` real, no se desplegó EC2 y no se hicieron escrituras productivas. Falta autorización explícita para la siguiente fase.

## IA-03.5 — Implementación en backend principal

**Completada localmente; producción intacta.** Se creó `POST /voice/interpret`, se añadió únicamente `python-multipart`, se integraron adaptadores REST de Gemini y Groq, límites de audio/texto, validación semántica, rate limit y pruebas aisladas. Se conservaron REST, WSS, CONTROL, Vision Lab y Motion Lab.

Resultado detallado: `docs/ia03-5-integracion-backend.md`.

## IA-03.6 — Preparación del despliegue AWS EC2

**Procedimientos preparados localmente; ejecución detenida antes de producción.** Se crearon scripts PowerShell 5.1 para diagnóstico de solo lectura, respaldo protegido, configuración segura de claves y rollback. Se revisaron los seis documentos obligatorios y el paquete de 16 archivos. No se accedió a EC2, no se instaló nada, no se modificó `.env`, no se reinició `FastAPI_IoT` y no se modificó Caddy.

Informe: `docs/ia03-6-preparacion-aws.md`.

## IA-03.6.1 — Corrección del diagnóstico EC2

**Completada localmente; producción intacta.** Se corrigió la resolución de Python para no ejecutar `start_api.bat`, se añadió comparación explícita con el proceso FastAPI, auditoría ACL por SID, estados SHA-256 separados, salida uniforme y compatibilidad UTF-8 BOM para PowerShell 5.1. El harness aislado aprobó 22 pruebas.

Informe: `docs/ia03-6-1-correccion-diagnostico-ec2.md`.

## IA-03.6.3 — Compatibilidad final con producción

**Diagnóstico local completado; despliegue detenido.** El manifiesto del paquete coincide con EC2 (15/15 entradas y SHA-256 de `SHA256SUMS.txt`). `app/config.py` y `requirements.txt` productivos corresponden al baseline 2744336 al normalizar CRLF/LF; `app/main.py` no coincide ni con el baseline ni con el paquete actualizado y queda pendiente de comparación controlada mediante el archivo productivo. Se confirmó que `python-multipart==0.0.34` no declara dependencias y que el flujo de texto no necesita FFprobe. No se accedió a AWS, RDS ni GitHub remoto, y no se modificó código funcional.

Informe: `docs/ia03-6-3-compatibilidad-produccion.md`.

## IA-03.6.4 — Comparación controlada de `main.py` productivo

**Comparación completada; integración y ACL detenidas.** La copia productiva de `app/main.py` coincide con el SHA esperado. Es funcionalmente igual al backend actualizado salvo que no registra `demo_remote` ni `voice`; conserva CORS, redacción de logs, middleware, health, health DB, excepciones y WebSocket. La propuesta agrega únicamente `voice` y no reintroduce `demo_remote`. Se detectó que `configure-voice-keys.ps1` escribe `.env` en el mismo path y no restaura ante cualquier fallo posterior, por lo que requiere corrección transaccional antes de uso. No se modificó código funcional, paquete, ACL, `.env` ni producción.

Informe: `docs/ia03-6-4-comparacion-main-produccion.md`.

## IA-03.6.5 — Integración definitiva compatible con producción

**Preparación local completada — APTO CON OBSERVACIONES; producción intacta.** `app/main.py` local conserva la referencia productiva y agrega únicamente `voice.router`; `demo_remote` no se registra ni se elimina. Se endurecieron configuración transaccional de `.env`, respaldo protegido, diagnóstico/aplicación ACL reversible y rollback sin reinicio automático. La suite completa pasó fuera del sandbox (176/43); el bloqueo quedó identificado como restricción de sockets del sandbox. El paquete candidato corregido conserva 22/22 entradas SHA-256 y usa manifiesto `980f40a1...` tras convertir dos scripts a UTF-8 BOM para PowerShell 5.1. Falta comparar dependencias y ACL efectiva en EC2.

Informe: `docs/ia03-6-5-integracion-definitiva-segura.md`.

## IA-03.6.6 — Validación final y liberación del candidato

**Completada localmente — APTO CON OBSERVACIONES; producción intacta.** El bloqueo de asyncio quedó atribuido al sandbox de Codex; fuera del sandbox las sondas y la suite completa pasaron. El candidato `7c16fcd` obtuvo 176 aprobadas, 43 omitidas y conserva 50 rutas productivas más `POST /voice/interpret`. El paquete corregido tiene 23 archivos, 22/22 hashes y manifiesto `980f40a1...`. Pendientes: comparación de dependencias y ACL efectiva en EC2.

Informe: `docs/ia03-6-6-validacion-final-regresiones.md`.

## IA-03.6.7 — Corrección puntual de scripts de despliegue

**Completada localmente — APTO PARA REVISIÓN HUMANA; producción intacta.** Se corrigieron los cuatro scripts operativos para exigir paquete explícito e integridad previa, usar Python verificable sin ejecutar wrappers, proteger respaldos independientes, aplicar/restaurar ACL de forma reversible, preservar bytes/codificación/SDDL de `.env`, impedir re-registro de tareas y evitar borrado de archivos no demostrados como propios del despliegue. Los cuatro scripts pasan parser PowerShell 5.1, el arnés aislado de ACL/rollback/manifiesto y las 22 pruebas del diagnóstico. El paquete conserva 23 archivos y 22/22 entradas; el manifiesto final es `227009e6c8c007a50fef14f1abf3fb5f513482308754eceb79353e364f072d51`.

Informe: `docs/ia03-6-7-correcciones-seguridad-despliegue.md`.

La ejecución EC2, configuración de claves, instalación de dependencias/FFprobe, cambios ACL reales, reinicios y rollback productivo siguen detenidos y requieren autorización posterior.

## IA05 — Transformación definitiva del producto

**Implementada localmente y publicada sin cambios de backend ni producción.** La interfaz quedó reducida a login y control de voz. Se retiraron del producto el modo local, vehículos simulados, modo remoto de prueba, proveedor alternativo, confirmación manual, grabación manual, JSON crudo y consolas técnicas. Se añadió escucha continua con estados explícitos, palabra completa `carrito`, delimitación por silencio, cola ordenada sin límite de sesión, deduplicación, autoejecución condicionada a catálogo/dispositivo y prioridad de `DETENER`.

La evidencia y las limitaciones están en `docs/ia05-producto-final.md`. No se usaron claves reales, no se realizaron solicitudes de IA, no se conectó hardware y no se modificaron backend, AWS, RDS, ACL, `.env`, Caddy, Vision Lab ni Motion Lab.

## IA05 — Corrección funcional definitiva

**Corrección local completada; publicación pendiente de cierre.** Se corrigieron la pérdida de continuaciones durante `onend`, la presentación tardía de resultados de IA, la separación entre transporte WSS y estado físico, los textos internos de estado y el espacio de transcripción. El estado `device_ready` es ahora el único que habilita movimientos. Informe: `docs/ia05-correccion-funcional.md`.

## Riesgos y limitaciones

- `ffprobe` es opcional localmente; en producción debe instalarse y documentarse para validar duración con evidencia.
- El SDK de Gemini evoluciona; el adaptador usa `genai.Client`, `Part.from_bytes`, `generate_content` y salida JSON configurable, tal como solicita la práctica.
- El WSS confirma publicación del evento, no ejecución física.

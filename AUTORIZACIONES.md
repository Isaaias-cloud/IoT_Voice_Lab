# Registro de autorizaciones

| Fecha | Operación | Estado | Evidencia |
|---|---|---|---|
| 2026-12-07 | Auditoría de archivos locales de referencia | AUTORIZADA por el prompt | Lectura solamente |
| 2026-12-07 | Creación de código y documentación dentro de `IoT_Voice_Lab` | AUTORIZADA por el prompt | Cambios locales |
| 2026-12-07 | Uso de claves reales de Gemini/Groq | NO SOLICITADO | No se usaron |
| 2026-12-07 | Escrituras REST de producción | NO AUTORIZADA | No realizadas |
| 2026-12-07 | Despliegue EC2/Caddy/tarea programada | NO AUTORIZADA | No realizado |
| 2026-12-07 | Push GitHub / activación Pages | NO AUTORIZADA | No realizado |
| 2026-12-07 | Conexión de hardware | PROHIBIDA | No realizada |
| 2026-12-07 | Implementación local de wake word, control directo y entrada textual | AUTORIZADA por el prompt IA-03 | Cambios locales y mocks |
| 2026-12-07 | Copia a EC2, instalación, tarea programada, Caddy o reload | PENDIENTE | No realizado |
| 2026-12-07 | Publicación GitHub Pages / push remoto | PENDIENTE | No realizado |
| 2026-12-07 | Escrituras REST/WSS remotas de IA-03 | PENDIENTE | No realizadas |
| 2026-12-08 | Diagnóstico y propuesta de integración en FastAPI existente | AUTORIZADA por IA-03.4 | Solo lectura + documento local |
| 2026-12-08 | Modificación local de `Proyecto_carrito/python-apis`, endpoint `/voice/interpret`, `python-multipart`, Gemini/Groq, pruebas, paquete y commits locales | AUTORIZADA por IA-03.5 | Sin producción, sin `.env` real y sin escrituras RDS/WSS |
| 2026-12-08 | Despliegue EC2, `.env` de producción, reinicio `FastAPI_IoT`, Caddy, GitHub, RDS o hardware | NO AUTORIZADA | Detenido antes de producción |
| 2026-12-08 | Preparación local de diagnóstico EC2, respaldo, rollback y procedimiento seguro de claves | AUTORIZADA por IA-03.6 | Scripts no ejecutados contra EC2 |
| 2026-12-08 | Ejecución del diagnóstico en EC2, instalación, modificación `.env`, reinicio o despliegue | NO AUTORIZADA en esta fase | Esperar resultado y autorización posterior |
| 2026-12-08 | Corrección local IA-03.6.1 del diagnóstico, revisión de scripts y pruebas aisladas | AUTORIZADA por IA-03.6.1 | Sin AWS, sin cambios funcionales y sin producción |
| 2026-12-08 | Ejecución del diagnóstico corregido en EC2 | PENDIENTE | Esperar autorización y resultado real |
| 2026-12-08 | Revisión local IA-03.6.3 de hashes, dependencias, FFprobe y scripts con base en el diagnóstico real suministrado | AUTORIZADA por IA-03.6.3 | Sin acceso adicional a AWS y sin cambios productivos; `app/main.py` queda pendiente de comparación controlada |
| 2026-12-08 | Instalación de `python-multipart`, obtención/configuración de FFprobe, copia de archivos, reinicio o despliegue | NO AUTORIZADA en esta fase | Detenido antes de producción |
| 2026-12-08 | Comparación controlada local de `main.py` productivo y preparación de diff mínimo | AUTORIZADA por IA-03.6.4 | SHA verificado; diff no aplicado; sin AWS ni cambios funcionales |
| 2026-12-08 | Integración del endpoint, corrección ACL, modificación `.env`, instalación, reinicio o despliegue | NO AUTORIZADA en esta fase | Solo propuesta y validaciones pendientes |
| 2026-12-08 | Integración local IA-03.6.5, corrección de scripts, pruebas, paquete `deploy_voice_ia0365` y commits locales | AUTORIZADA por IA-03.6.5 | Sin AWS/RDS/GitHub/hardware; producción intacta |
| 2026-12-08 | Instalación, modificación ACL/.env, reinicio FastAPI, Caddy, proveedores Gemini/Groq o despliegue | NO AUTORIZADA | Detenerse antes de producción |
| 2026-12-08 | Corrección local de codificación UTF-8 BOM en dos scripts y regeneración del manifiesto del candidato | AUTORIZADA como corrección de compatibilidad PS5.1 | Sin cambios funcionales ni producción; nuevo SHA de manifiesto `980f40a1...` |
| 2026-12-08 | Validación IA-03.6.6, sondas asyncio fuera del sandbox y suite completa local | AUTORIZADA por IA-03.6.6 | Sin AWS/RDS/GitHub/hardware; dictamen APTO CON OBSERVACIONES |
| 2026-12-08 | Corrección local IA-03.6.7 de scripts, pruebas ACL aisladas, regeneración de manifiesto y documentación | AUTORIZADA por IA-03.6.7 | Scripts corregidos; paquete `deploy_voice_ia0365` 22/22; sin producción |
| 2026-12-08 | Ejecución EC2, cambios ACL/.env, claves reales, instalación, reinicio, rollback productivo o despliegue | NO AUTORIZADA | Detenerse antes de producción |
| 2026-12-08 | Finalización local IA04, sincronización frontend, parche reproducible del backend, pruebas, commit y publicación en el `origin` GitHub existente | AUTORIZADA por la solicitud IA04 | Sin cambios AWS/RDS/hardware; sin claves reales ni force push |
| 2026-12-08 | Push normal de `main` y verificación HTTPS de GitHub Pages y recursos publicados | REALIZADA bajo IA04 | `0a9c3a4..cb74b11`; HTML/CSS/JS/favicon HTTP 200 |
| 2026-12-09 | Transformación IA05 del frontend, pruebas locales, documentación, commit y publicación normal | AUTORIZADA por IA05 | Sin backend, AWS, RDS, hardware, claves reales ni cambios productivos |
| 2026-12-09 | Solicitudes reales a Gemini/Groq, despliegue EC2, `.env`, ACL, Caddy, reinicios o comandos físicos | NO AUTORIZADA / NO REALIZADA | Detenido antes de producción |
| 2026-12-09 | Corrección funcional IA05, pruebas específicas de `onend`, WSS, transcripción y documentación | AUTORIZADA por la solicitud IA05 | Sólo cambios locales; sin credenciales ni producción |
| 2026-12-09 | Push normal de la corrección IA05 y verificación HTTPS de Pages | REALIZADA bajo IA05 | `5cff6a5..cd6d771`; recursos publicados HTTP 200 |
| 2026-12-09 | Push normal de delimitación automática, temporizador absoluto y layout responsive | REALIZADA bajo IA05 | `b6309ae..718aa13`; recursos actualizados verificados por HTTPS |

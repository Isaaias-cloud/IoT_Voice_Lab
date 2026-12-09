# IA04 — Informe final de publicación

Fecha: 2026-12-08 (America/Mexico_City)

## Resultado

**PUBLICADO Y VERIFICADO.** IoT Voice Lab 5.3 fue sincronizado y publicado en el repositorio existente, sin crear otro repositorio, cambiar `origin`, renombrar el proyecto ni usar `force push`.

- Repositorio: [github.com/Isaaias-cloud/IoT_Voice_Lab](https://github.com/Isaaias-cloud/IoT_Voice_Lab)
- Rama publicada: `main`
- Commit funcional publicado: `cb74b11` — `IA04 finalize Voice Lab for publication`
- Push: `0a9c3a4..cb74b11  main -> main`
- GitHub Pages: [isaaias-cloud.github.io/IoT_Voice_Lab](https://isaaias-cloud.github.io/IoT_Voice_Lab/)

## Diagnóstico Git inicial y final

Inicialmente el workspace estaba limpio, en `main`, con `origin` apuntando a `https://github.com/Isaaias-cloud/IoT_Voice_Lab.git`, y 13 commits locales por delante del remoto. El remoto estaba en `0a9c3a4`.

Después de la publicación, el commit funcional `cb74b11` quedó en `origin/main`. El informe y la actualización de estado se registran en un commit documental posterior. No quedaron cambios funcionales sin commit.

## Cambios publicados

- Groq quedó como proveedor predeterminado.
- Gemini permanece como proveedor alternativo con advertencia sobre su disponibilidad gratuita.
- Se añadió renovación JWT mediante `/auth/refresh`, con rotación de access/refresh token y un único reintento tras HTTP 401.
- Se añadieron pruebas simuladas de renovación JWT, pérdida de autenticación, WSS autenticado, filtrado por vehículo y desconexión lógica.
- Se documentó la arquitectura definitiva: backend IoT principal, `POST /voice/interpret`, REST/WSS existentes y confirmación humana.
- Se documentó que `voice-api/` es un auxiliar local histórico y no una segunda API productiva.
- Se añadió `certifi==2026.11.20` al auxiliar y un ejemplo de arranque que establece `SSL_CERT_FILE` sin desactivar TLS.
- Se preparó [ia04-backend-production-sync.patch](ia04-backend-production-sync.patch) con las correcciones verificadas en producción: User-Agent de Groq, prompt semántico dedicado y `certifi` del backend principal.

No se copiaron archivos completos del backend principal al repositorio público.

## Pruebas ejecutadas

| Prueba | Resultado |
|---|---|
| `npm test` | **14 passed** |
| `npm run check` | **PASS** |
| `PYTHONPATH=voice-api python -m pytest -q voice-api/tests` | **12 passed** |
| Inspección de rutas relativas para Pages | **PASS** |
| Auditoría de patrones de secretos | **Sin credenciales reales detectadas** |
| Publicación HTML | **HTTP 200** |
| `assets/css/styles.css` | **HTTP 200** |
| `assets/js/app.js` | **HTTP 200** |
| `assets/js/config.js` | **HTTP 200** |
| `assets/js/api-client.js` | **HTTP 200** |
| `assets/icons/favicon.svg` | **HTTP 200** |

El resultado histórico real de Groq desde AWS permanece documentado como **11/11** y no se presentó como una nueva ejecución. No se realizaron pruebas físicas, desde celular, de audio real ni movimientos de hardware en esta fase.

## Backend externo

El backend principal externo no fue modificado, desplegado ni reiniciado. La sincronización pendiente está limitada al parche reproducible:

- `certifi==2026.11.20` en `requirements.txt`.
- `SSL_CERT_FILE` apuntando al `cacert.pem` de ese intérprete antes de Uvicorn.
- `headers = {**headers, "User-Agent": "VoiceLab/1.0"}` en `_request_json`.
- `_groq_semantic_prompt(catalog, text)` separado del prompt de Gemini.
- `_groq_chat` usando el prompt dedicado y conservando el texto del usuario en el mensaje `user`.

Aplicar ese parche requiere el procedimiento autorizado del repositorio backend; no se realizó automáticamente desde esta workspace.

## Restricciones confirmadas

No se modificaron AWS EC2, RDS, firmware, hardware, Vision Lab, Motion Lab, Caddy ni el frontend original del backend. No se ejecutaron migraciones, movimientos remotos, solicitudes reales a proveedores ni cambios de `.env` productivo. No se activó facturación.

## Limitaciones

- Gemini puede no estar disponible en el nivel gratuito.
- FFprobe y `python-multipart` siguen siendo prerrequisitos de producción documentados.
- GitHub Pages confirma que los recursos estáticos publican; no sustituye una prueba autenticada contra API, RDS, WSS o hardware.
- La prueba final desde celular queda pendiente de ejecución manual.

## Procedimiento breve para la prueba desde celular

1. Abrir la URL de Pages desde Chrome/Safari móvil.
2. Verificar que el certificado HTTPS sea válido.
3. Elegir modo local para una prueba sin red, o iniciar sesión con una cuenta autorizada para validar la interfaz remota.
4. Activar el micrófono explícitamente y pronunciar «carrito, avanza».
5. Confirmar que aparezcan transcripción, JSON, código 1 y una propuesta pendiente.
6. Cancelar la propuesta o confirmar solo si existe autorización explícita para una prueba remota.
7. No activar modo remoto, armado ni enviar `DETENER`/movimientos si no existe autorización operativa.

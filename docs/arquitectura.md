# Arquitectura definitiva

## Componentes

1. Frontend estático HTML5/CSS3/Bootstrap 5/JavaScript ES6+, compatible con GitHub Pages.
2. Backend IoT principal existente: autenticación JWT, catálogo autorizado, RDS, REST de comandos y WSS.
3. Integración `POST /voice/interpret` dentro del backend principal. Recibe audio o texto con multipart, consulta el catálogo autorizado y devuelve una propuesta estricta.
4. Groq como proveedor predeterminado y Gemini como alternativa. Ningún proveedor recibe el JWT ni herramientas de ejecución.

`voice-api/` permanece únicamente como auxiliar local histórico para pruebas; no forma parte de la topología productiva definitiva.

## Flujo seguro

1. El usuario inicia sesión o elige modo local.
2. El micrófono se activa explícitamente; SpeechRecognition no permanece activo al ocultar la página.
3. La palabra completa `carrito` habilita la interpretación de una sola instrucción.
4. El backend valida activación, catálogo, códigos, negaciones, multiplicidad, límites y respuesta estructurada.
5. El frontend muestra transcripción, JSON, código, nombre y duración.
6. La confirmación humana envía el contrato REST existente solo si el modo remoto está explícitamente armado.
7. WSS informa publicación y estado de conexión; no se interpreta como prueba de ejecución física.

## Reglas de seguridad

- El modelo clasifica; no ejecuta herramientas, rutas ni movimientos.
- Códigos 7 (`DEMO`) y 11 (`APAGAR`) están bloqueados.
- `DETENER` invalida propuestas pendientes y tiene prioridad.
- Se rechazan negaciones, ambigüedad, múltiples instrucciones y prompt injection.
- El JWT se renueva con `/auth/refresh` y rotación; no se envía a Gemini/Groq.
- La validación SSL permanece activa mediante `certifi` y `SSL_CERT_FILE` en el arranque de producción.
- No se activan facturación, reintentos automáticos de proveedor ni ejecución al reconectar.

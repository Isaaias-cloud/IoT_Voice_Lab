# IA-03 — Activación por voz

## Alternativa seleccionada

Se selecciona `SpeechRecognition`/`webkitSpeechRecognition` del navegador cuando está disponible, con `continuous=true`, `interimResults=true` y `lang=es-MX`. La interfaz muestra explícitamente que el reconocimiento puede usar un servicio externo del navegador. No se envían fragmentos ambientales continuamente a Gemini o Groq.

Cuando el navegador no ofrece SpeechRecognition, el usuario usa **grabación manual de frase completa**: debe incluir CARRITO. El audio se envía una sola vez y el backend verifica nuevamente la palabra de activación en la transcripción del proveedor.

## Estados

`DESACTIVADO → ESPERANDO_CARRITO → ESCUCHANDO_INSTRUCCION → PROCESANDO_IA → PROPUESTA_PENDIENTE → EJECUTANDO_COMANDO_LOGICO`.

Los errores pasan a `ERROR`; al terminar una activación se vuelve a `ESPERANDO_CARRITO` si la escucha sigue habilitada. La activación es de un solo uso.

La escucha se deshabilita al ocultar la página. No se garantiza funcionamiento con la pantalla bloqueada ni en Safari/iOS cuando el navegador no expone la API.

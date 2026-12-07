# Tutorial Groq

1. Crear una clave en [Groq Console](https://console.groq.com/keys).
2. Revisar modelos, límites y retención vigentes; no asumir gratuidad ilimitada.
3. Configurar directamente en `voice-api/.env`: `GROQ_API_KEY`, `GROQ_TRANSCRIPTION_MODEL` y `GROQ_CHAT_MODEL`.
4. El valor inicial de Whisper es `whisper-large-v3-turbo`; el chat usa `openai/gpt-oss-20b` porque la documentación actual lo lista para Structured Outputs. Verificar disponibilidad del plan antes de usarlo.
5. Ejecutar pruebas locales con mocks y luego una prueba explícita, aislada y autorizada.
6. Revocar y rotar la clave desde Groq Console.

El adaptador ejecuta dos etapas: `audio.transcriptions.create` y `chat.completions.create` con `response_format` JSON Schema. No envía el JWT al proveedor.

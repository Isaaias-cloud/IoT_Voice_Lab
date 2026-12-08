# Tutorial Gemini

1. Crear una clave en [Google AI Studio](https://aistudio.google.com/apikey).
2. Revisar el plan y sus límites actuales; no habilitar facturación sin autorización.
3. Copiar `voice-api/.env.example` a `.env` y escribir `GEMINI_API_KEY` directamente en ese archivo.
4. Configurar `GEMINI_MODEL` según la documentación vigente.
5. Instalar dependencias y arrancar Uvicorn según el README.
6. Probar `/docs` local con un JWT válido y un audio permitido.
7. Revocar/rotar la clave desde AI Studio si se expone.

El adaptador usa `google-genai`, `genai.Client`, `Part.from_bytes`, `generate_content`, `response_mime_type=application/json` y un esquema JSON, como requiere esta práctica. La documentación oficial actual también muestra el flujo Interactions API; antes de producción se debe confirmar la versión instalada y ajustar el adaptador si `generate_content` deja de estar disponible.

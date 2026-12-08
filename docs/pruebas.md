# Pruebas

## Automatizadas locales

```powershell
npm test
cd voice-api
python -m pytest tests
```

Cobertura mínima incluida: propuesta estricta, campos extra, negación, órdenes múltiples, códigos bloqueados, duración DETENER, firma de audio, audio vacío y tamaño máximo; además CARRITO como palabra completa, pausa entre activación/instrucción, ausencia de activación, control directo simulado e invalidación de una confirmación tardía tras DETENER.

## Matriz funcional pendiente

| Caso | Estado |
|---|---|
| Voz clara, sinónimos y transcripción | PENDIENTE: requiere clave/configuración |
| Negación, ambigüedad, orden múltiple | APROBADO por reglas/mocks |
| Silencio, ruido, micrófono denegado | PENDIENTE en navegador real |
| Gemini | PENDIENTE: no se usó clave real |
| Groq + Whisper | PENDIENTE: no se usó clave real |
| REST/WSS producción | PENDIENTE: DNS inaccesible durante auditoría |
| Doce códigos válidos | PENDIENTE: requiere autorización de escrituras |
| Hardware conectado | NO REALIZADO; prohibido |

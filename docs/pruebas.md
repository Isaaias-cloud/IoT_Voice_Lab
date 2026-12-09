# Pruebas

## Comandos locales

```powershell
npm run check
npm test
Set-Location voice-api
python -m pytest -q tests
```

La suite frontend cubre autenticación y renovación JWT, HTTPS/WSS, filtrado de vehículo, catálogo y validación semántica, dispositivo no disponible, deduplicación, recuperación de una sola instancia, ventana de activación, silencio de 800 ms, prioridad de `DETENER` y respuestas tardías.

La suite de `wake-word-manager` incluye una prueba de 30 instrucciones consecutivas en una misma sesión de escucha. Las pruebas de transporte usan dobles locales; no realizan solicitudes a Groq, Gemini, AWS, RDS ni hardware.

## Resultado IA05

| Comprobación | Resultado |
|---|---|
| Sintaxis `assets/js/app.js` | APROBADO |
| Suite frontend | 18/18 aprobadas |
| 30 instrucciones consecutivas | APROBADO |
| Resultado final duplicado | APROBADO |
| Reinicio tras `onend`, una instancia | APROBADO |
| Activación separada de instrucción | APROBADO |
| Espera máxima tras `carrito` | APROBADO |
| Dispositivo no disponible bloquea movimiento | APROBADO |
| Prioridad de `DETENER` y respuesta tardía | APROBADO |
| Solicitud real a proveedor o hardware | NO EJECUTADA |

Las pruebas Python auxiliares y las comprobaciones de Pages se reportan con su salida exacta en [ia05-producto-final.md](ia05-producto-final.md).

## Corrección funcional IA05

La regresión específica del navegador se reprodujo con mocks: resultado final seguido de `onend`, `carrito` e instrucción en eventos distintos, reinicio, deduplicación, vencimiento de captura y una solicitud multipart única a `/voice/interpret`. El resultado actual es 27/27 frontend y 12/12 Python. El detalle causal está en [ia05-correccion-funcional.md](ia05-correccion-funcional.md).

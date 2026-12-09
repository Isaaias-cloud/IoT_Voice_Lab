# Pruebas

## Automatizadas locales

```powershell
npm test
cd voice-api
python -m pytest tests
```

La suite frontend cubre catálogo, activación `carrito`, confirmación/cancelación, expiración, prioridad de `DETENER`, respuestas tardías, ausencia de duplicados, renovación JWT y endpoints HTTPS/WSS. La suite auxiliar cubre propuesta estricta, negación, órdenes múltiples, códigos bloqueados, duración de `DETENER`, firma de audio, audio vacío y tamaño máximo.

## Correcciones sincronizadas

El parche reproducible [ia04-backend-production-sync.patch](ia04-backend-production-sync.patch) contiene únicamente las correcciones verificadas en producción:

- `certifi==2026.11.20` y `SSL_CERT_FILE` configurado antes de Uvicorn.
- `User-Agent: VoiceLab/1.0` en solicitudes de proveedores.
- Prompt semántico exclusivo de Groq, con catálogo dinámico, ejemplos, oposiciones y rechazos.

El parche está dirigido al backend principal externo. `voice-api/` no es una copia de ese backend.

## Resultado histórico real de Groq

Estas 11 comprobaciones fueron ejecutadas previamente desde AWS y se conservan como evidencia histórica; no son una nueva ejecución de Codex ni se presentan como pruebas físicas:

| Entrada | Código esperado |
|---|---:|
| carrito avanza | 1 |
| carrito, avanza | 1 |
| carrito retrocede | 3 |
| carrito detente | 0 |
| carrito haz lo contrario de retroceder | 1 |
| carrito haz lo contrario de avanzar | 3 |
| carrito gira a la izquierda | 2 |
| carrito ilumina el camino | 8 |
| carrito no avances | null |
| carrito avanza y retrocede | null |
| avanza | null |

Resultado histórico informado: **11/11**.

## Matriz de validación

| Caso | Tipo | Estado |
|---|---|---|
| Proveedor Groq predeterminado | Automatizada local | APROBADO |
| Gemini alternativo y advertencia de cuota | Inspección local | APROBADO |
| Catálogo dinámico y códigos 7/11 bloqueados | Automatizada local | APROBADO |
| Expiración y cancelación de propuesta | Automatizada local | APROBADO |
| Respuesta tardía invalidada por `DETENER` | Automatizada local | APROBADO |
| Desconexión WSS y pérdida de autenticación | Automatizada simulada | APROBADO |
| Ausencia de solicitudes duplicadas | Automatizada simulada | APROBADO |
| Rutas relativas para GitHub Pages | Inspección local | APROBADO |
| Gemini con clave real | Producción histórica | NO EJECUTADO EN ESTA FASE |
| Groq con clave real | Producción histórica | 11/11 informado; no repetir |
| Audio real desde navegador/celular | Manual | NO AFIRMADO |
| Hardware y movimientos físicos | Manual | NO REALIZADO |

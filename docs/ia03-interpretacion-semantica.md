# IA-03 — Interpretación semántica

Gemini y Groq reciben instrucciones explícitas para comprender paráfrasis y relaciones de oposición. JavaScript no elige el código por palabras clave; solo valida la respuesta, el catálogo y la activación. La validación independiente rechaza ausencia de CARRITO, negaciones, órdenes múltiples, inyección de prompt, códigos 7/11 y respuestas fuera de Pydantic.

Relaciones entregadas al modelo:

- vehículo: AVANZAR ↔ RETROCEDER;
- giro: IZQUIERDA ↔ DERECHA;
- pala: GIRAR_PALA_IZQUIERDA ↔ GIRAR_PALA_DERECHA;
- vista/pala: MIRAR_ARRIBA ↔ MIRAR_ABAJO;
- `deja de moverte` → DETENER;
- no se inventa un opuesto para ruido, luz o velocidad.

Las pruebas automatizadas cubren `carrito, haz lo contrario de retroceder`, negaciones, múltiples órdenes y ausencia de activación. Las pruebas con proveedores reales siguen pendientes de ejecución con las claves del usuario.

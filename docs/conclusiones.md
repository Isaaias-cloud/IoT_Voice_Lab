# Conclusiones académicas

IoT Voice Lab terminó como una interfaz de producto autenticada y mínima: login, vehículo autorizado y control de voz. La activación requiere la palabra completa `carrito`; la instrucción se delimita automáticamente, se valida contra el catálogo real y solo entonces puede enviarse al contrato de comando existente.

La implementación separa intención persistente de escucha, captura, interpretación, cola, ejecución y recuperación. La deduplicación, la prioridad de `DETENER`, el bloqueo por dispositivo no disponible y la invalidación de respuestas tardías evitan que una respuesta repetida o atrasada se convierta en una segunda orden.

La evidencia local cubre regresiones, sesiones JWT, WSS simulado, 30 instrucciones consecutivas y diseño responsive por inspección. No incluye audio real en un celular, movimiento físico, claves reales ni una certificación de producción; WSS y HTTP solo prueban transporte/publicación según el contrato disponible.

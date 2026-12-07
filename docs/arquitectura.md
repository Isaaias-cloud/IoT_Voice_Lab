# Arquitectura

## Componentes

1. Frontend estático: captura audio tras acción explícita, presenta transcripción/propuesta y controla confirmación.
2. `voice-api`: autentica mediante `/auth/me` y `/me/vehiculos`, consulta el catálogo autorizado e invoca un adaptador de IA.
3. Backend IoT existente: registra el comando y publica WSS. No fue modificado.

La duración de la propuesta solo se usa en simulación y no se envía al contrato principal. La respuesta REST y el evento WSS se muestran como etapas distintas.

## Reglas de seguridad

- El proveedor recibe audio y contexto mínimo; nunca el JWT.
- El modelo no recibe herramientas de ejecución.
- La validación Pydantic y las reglas de negación/multiplicidad son independientes del modelo.
- Todo comando remoto exige sesión, catálogo, WSS, dispositivo desconectado, modo de prueba y armado manual.

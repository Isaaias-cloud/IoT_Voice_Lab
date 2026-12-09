# Arquitectura del producto final

## Componentes

1. Frontend estático HTML5/CSS3/JavaScript ES modules, compatible con GitHub Pages.
2. Backend IoT principal existente: JWT, catálogo autorizado, RDS, REST de comandos y WSS.
3. `POST /voice/interpret`, integrado en el backend principal y conservando sus contratos existentes.
4. Groq fijo para interpretación semántica. Las claves viven fuera del frontend.

`voice-api/` y `simulation-adapter.js` son auxiliares de laboratorio y mocks internos; no forman parte del flujo publicado.

## Máquina de estados

```text
MICROFONO_DESACTIVADO
        ↓ clic explícito
ESPERANDO_CARRITO ← RECUPERANDO_ESCUCHA ← motor de voz finalizado
        ↓ palabra completa carrito
CAPTURANDO_INSTRUCCION
        ↓ final + 800 ms de silencio
INTERPRETANDO
        ↓ propuesta válida + dispositivo disponible
EJECUTANDO
        ↓ respuesta / evento WSS
RECUPERANDO_ESCUCHA → ESPERANDO_CARRITO
```

`ERROR` se reserva para permisos, captura o fallos no recuperables. La intención de escuchar (`enabled`) es independiente de la instancia de `SpeechRecognition`, de la instrucción en captura y de la solicitud de IA.

## Delimitación y deduplicación

- `carrito` solo coincide como palabra completa, sin aceptar prefijos.
- Tras activarlo hay 5 s para comenzar la instrucción y 8 s como máximo por captura.
- El último resultado final espera aproximadamente 800 ms de silencio antes de encolarse.
- El frontend conserva una cola ordenada de instrucciones; no existe un contador máximo de comandos por sesión.
- Los resultados finales se deduplican por índice y texto para que un evento repetido no produzca dos solicitudes.
- La escucha se recupera tras `onend` con la misma instancia; `disable()` cancela cualquier reinicio pendiente.

## Ejecución y seguridad

La propuesta se valida contra el catálogo real, bloquea negaciones, ambigüedad, órdenes múltiples y códigos no autorizados. La interpretación se muestra aunque el dispositivo esté apagado; un movimiento no se envía sin el estado WSS `device_ready`. El frontend utiliza el contrato REST existente (`id_comando`, `conectado`, `origen`) y no añade llamadas físicas nuevas. `DETENER` invalida la generación en curso, vacía la cola y evita que una respuesta tardía reactive movimiento.

La entrega HTTP/WSS se muestra como publicación o entrega; nunca como confirmación de movimiento físico. La expiración del JWT detiene la escucha y devuelve a login tras fallar la renovación rotatoria.

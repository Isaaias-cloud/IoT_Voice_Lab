# Contrato WSS

Endpoint: `wss://api-iot-26.duckdns.org/ws/vehiculo/{id_vehiculo}?token=ACCESS_TOKEN`.

El cliente filtra por vehículo, descarta JSON inválido, usa generaciones para invalidar callbacks obsoletos y reconecta con backoff limitado. Reconectar no reenvía comandos. Eventos observados en el código local: `estado_actual`, `nuevo_movimiento`, `device_connected`, `device_ready`, `device_disconnected`, `estado_ack`, `telemetria_dispositivo`, `error`, además de eventos de demos/renovación.

`nuevo_movimiento` con `entregado:false` y `estado_entrega:REGISTRADO_SIN_DISPOSITIVO` confirma publicación/registro sin hardware; no confirma ejecución física ni ACK físico.

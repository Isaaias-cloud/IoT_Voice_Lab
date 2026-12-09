export const DEVICE_STATES = Object.freeze({ UNKNOWN: 'desconocido', CONNECTED: 'conectado', READY: 'preparado', DISCONNECTED: 'desconectado' });

export function initialDeviceState() {
  return { connected: false, ready: false, status: DEVICE_STATES.UNKNOWN, lastEvent: '—' };
}

export function reduceDeviceState(previous = initialDeviceState(), event = {}) {
  const next = { ...previous, lastEvent: event.event || previous.lastEvent };
  switch (event.event) {
    case 'device_connected':
      return { ...next, connected: true, ready: false, status: DEVICE_STATES.CONNECTED };
    case 'device_ready': {
      const connected = event.conectado !== false;
      return { ...next, connected, ready: connected, status: connected ? DEVICE_STATES.READY : DEVICE_STATES.UNKNOWN };
    }
    case 'device_disconnected':
      return { ...next, connected: false, ready: false, status: DEVICE_STATES.DISCONNECTED };
    case 'estado_actual': {
      const connected = event.device_conectado === true;
      return { ...next, connected, ready: false, status: connected ? DEVICE_STATES.CONNECTED : DEVICE_STATES.UNKNOWN };
    }
    case 'estado_ack':
    case 'nuevo_movimiento':
    case 'telemetria_dispositivo':
    case 'error':
    default:
      return next;
  }
}

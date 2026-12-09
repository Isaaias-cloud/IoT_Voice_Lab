export const CONFIG = Object.freeze({
  apiBaseUrl: 'https://api-iot-26.duckdns.org', voiceApiBaseUrl: 'https://api-iot-26.duckdns.org', wsBaseUrl: 'wss://api-iot-26.duckdns.org',
  defaultProvider: 'groq',
  maxRecordingMs: 8000, maxAudioBytes: 2097152, requestTimeoutMs: 30000, wsReconnectMaxAttempts: 5, wsReconnectBaseMs: 1000,
  stopCode: 0, blockedCodes: Object.freeze([7, 11]),
  commands: Object.freeze([{code:0,name:'DETENER'},{code:1,name:'AVANZAR'},{code:2,name:'GIRAR_IZQUIERDA'},{code:3,name:'RETROCEDER'},{code:4,name:'GIRAR_DERECHA'},{code:5,name:'ACTIVAR_RUIDO'},{code:6,name:'VELOCIDAD'},{code:7,name:'DEMO'},{code:8,name:'LUZ'},{code:9,name:'GIRAR_PALA_IZQUIERDA'},{code:10,name:'GIRAR_PALA_DERECHA'},{code:11,name:'APAGAR'},{code:12,name:'MIRAR_ARRIBA'},{code:13,name:'MIRAR_ABAJO'}]),
});
export const wsPath = (vehicleId, token) => `${CONFIG.wsBaseUrl}/ws/vehiculo/${encodeURIComponent(vehicleId)}?token=${encodeURIComponent(token)}`;

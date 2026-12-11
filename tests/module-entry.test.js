import test from 'node:test';
import assert from 'node:assert/strict';
import { createVoiceModule } from '../assets/js/voice-module.js';

function services() {
  return {
    sessionContext: { getSelectedVehicleId: () => 4 },
    eventBus: { subscribe: () => () => {} },
    catalogAdapter: { list: () => [
      { id: 1, code: 0, name: 'DETENER' },
      { id: 2, code: 1, name: 'AVANZAR' },
    ] },
    controlBroker: { publish: async (intent) => ({ published: true, intent }), stop: async () => ({ published: true }) },
    modalityManager: { activate: async () => {}, deactivate: async () => {}, getState: () => ({ active: 'VOZ' }) },
    voiceInterpreter: async () => ({ valido: true, transcripcion: 'carrito avanza', codigo: 1, duracion_ms: 500 }),
  };
}

test('Voice entrypoint no crea micrófono ni sesión al importar', () => {
  const module = createVoiceModule({ mode: 'integrated', services: services() });
  assert.equal(module.mode, 'integrated');
  assert.equal(module.mounted, false);
  assert.equal(module.wakeWord, null);
});

test('Voice publica mediante ControlBroker y conserva el vehículo del host', async () => {
  const calls = [];
  const injected = services();
  injected.controlBroker.publish = async (intent) => { calls.push(intent); return { published: true }; };
  const module = createVoiceModule({ mode: 'integrated', services: injected });
  module.vehicleId = 4;
  await module.publish({ id_comando: 2, codigo: 1, nombre: 'AVANZAR' });
  assert.equal(calls[0].source, 'VOZ');
  assert.equal(calls[0].vehicleId, 4);
  assert.equal(calls[0].commandId, 2);
});

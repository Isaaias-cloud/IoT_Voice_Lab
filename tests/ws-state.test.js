import test from 'node:test';
import assert from 'node:assert/strict';
import { DEVICE_STATES, initialDeviceState, reduceDeviceState } from '../assets/js/ws-state.js';

test('estado_actual no se confunde con transporte WSS ni con dispositivo preparado', () => {
  const state = reduceDeviceState(initialDeviceState(), { event: 'estado_actual', id_vehiculo: 1, device_conectado: false, estado: { conectado: true } });
  assert.equal(state.status, DEVICE_STATES.UNKNOWN); assert.equal(state.connected, false); assert.equal(state.ready, false); assert.equal(state.lastEvent, 'estado_actual');
});

test('un ESP ya conectado antes del cliente queda conectado pero no preparado', () => {
  const state = reduceDeviceState(initialDeviceState(), { event: 'estado_actual', id_vehiculo: 1, device_conectado: true, estado: { conectado: true } });
  assert.equal(state.status, DEVICE_STATES.CONNECTED); assert.equal(state.connected, true); assert.equal(state.ready, false);
});

test('device_connected y device_ready son estados distintos', () => {
  const connected = reduceDeviceState(initialDeviceState(), { event: 'device_connected', id_vehiculo: 1, conectado: true });
  assert.equal(connected.status, DEVICE_STATES.CONNECTED); assert.equal(connected.ready, false);
  const ready = reduceDeviceState(connected, { event: 'device_ready', id_vehiculo: 1, conectado: true, protocolo: 2 });
  assert.equal(ready.status, DEVICE_STATES.READY); assert.equal(ready.ready, true);
});

test('eventos de movimiento y ACK no inventan preparación física', () => {
  const state = reduceDeviceState({ connected: true, ready: true, status: DEVICE_STATES.READY, lastEvent: 'device_ready' }, { event: 'nuevo_movimiento', entregado: false });
  const ack = reduceDeviceState(state, { event: 'estado_ack', valido: true });
  assert.equal(state.ready, true); assert.equal(ack.ready, true); assert.equal(ack.lastEvent, 'estado_ack');
});

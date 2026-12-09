import test from 'node:test';
import assert from 'node:assert/strict';
import { CommandController } from '../assets/js/command-controller.js';

const cat = { byCode: new Map([[0, { codigo: 0, id_comando: 10 }], [1, { codigo: 1, id_comando: 11 }]]) };

test('una orden de movimiento exige control armado', async () => {
  let calls = 0;
  const c = new CommandController({ catalog: cat, vehicleId: 1, api: { command: async () => { calls += 1; } }, simulation: { send: async () => ({}) }, getState: () => ({ armed: false, remote: true, wssConnected: true, deviceConnected: false }) });
  c.setProposal({ valido: true, codigo: 1, duracion_ms: 1000, transcripcion: 'Avanza' });
  await assert.rejects(c.confirm(), /no habilitado/); assert.equal(calls, 0);
});

test('un transporte de prueba interno no escribe en API cuando el dispositivo está disponible', async () => {
  let calls = 0;
  const c = new CommandController({ catalog: cat, vehicleId: 1, api: { command: async () => { calls += 1; } }, simulation: { send: async x => x }, getState: () => ({ armed: true, remote: false, deviceConnected: true }) });
  c.setProposal({ valido: true, codigo: 1, duracion_ms: 1000, transcripcion: 'Avanza' });
  const result = await c.confirm(); assert.equal(result.command.codigo, 1); assert.equal(calls, 0);
});

test('DETENER invalida una respuesta tardía y conserva prioridad', async () => {
  let resolve;
  const c = new CommandController({ catalog: cat, vehicleId: 1, api: { command: async (_, body) => body.origen === 'DETENER' ? { entregado: true } : new Promise(r => { resolve = r; }) }, getState: () => ({ armed: true, remote: true, wssConnected: true, deviceConnected: true }) });
  c.setProposal({ valido: true, codigo: 1, duracion_ms: 1000, transcripcion: 'Avanza' });
  const pending = c.confirm(); await new Promise(r => setImmediate(r)); await c.stop(); resolve({ entregado: true, id_ejecucion: 99 });
  await assert.rejects(pending, /invalidado/);
});

test('un movimiento se publica aunque el dispositivo esté apagado', async () => {
  let request;
  const c = new CommandController({ catalog: cat, vehicleId: 1, api: { command: async (id, body) => { request = { id, body }; return { entregado: false }; } }, getState: () => ({ armed: true, remote: true, wssConnected: true, deviceConnected: false }) });
  c.setProposal({ valido: true, codigo: 1, duracion_ms: 1000, transcripcion: 'Avanza' });
  await c.confirm();
  assert.deepEqual(request, { id: 1, body: { id_comando: 11, conectado: false, origen: 'VOZ' } });
});

test('un estado físico desconocido no bloquea la publicación WSS', async () => {
  let request;
  const c = new CommandController({ catalog: cat, vehicleId: 1, api: { command: async (id, body) => { request = { id, body }; return { entregado: false }; } }, getState: () => ({ armed: true, remote: true, wssConnected: true, deviceConnected: false, deviceStatus: 'desconocido' }) });
  c.setProposal({ valido: true, codigo: 1, duracion_ms: 1000, transcripcion: 'Avanza' });
  await c.confirm();
  assert.deepEqual(request, { id: 1, body: { id_comando: 11, conectado: false, origen: 'VOZ' } });
});

test('un movimiento no se envía cuando WSS no está disponible', async () => {
  let calls = 0;
  const c = new CommandController({ catalog: cat, vehicleId: 1, api: { command: async () => { calls += 1; } }, getState: () => ({ armed: true, remote: true, wssConnected: false, deviceConnected: false }) });
  c.setProposal({ valido: true, codigo: 1, duracion_ms: 1000, transcripcion: 'Avanza' });
  await assert.rejects(c.confirm(), /WSS no disponible/);
  assert.equal(calls, 0);
});

test('estado conectado aunque aún no preparado usa el contrato REST existente', async () => {
  let request;
  const c = new CommandController({ catalog: cat, vehicleId: 4, api: { command: async (id, body) => { request = { id, body }; return { id_ejecucion: 42, entregado: true }; } }, getState: () => ({ armed: true, remote: true, wssConnected: true, deviceConnected: true, deviceReady: false }) });
  c.setProposal({ valido: true, codigo: 1, duracion_ms: 1000, transcripcion: 'Avanza' });
  await c.confirm(); assert.deepEqual(request, { id: 4, body: { id_comando: 11, conectado: true, origen: 'VOZ' } });
});

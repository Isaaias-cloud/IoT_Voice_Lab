import test from 'node:test';
import assert from 'node:assert/strict';
import { DemoRunner, VOICE_DEMO, createVoiceDemoPlan, detectDemoIntent, isStopIntent } from '../assets/js/demo-runner.js';

const catalog = { byCode: new Map([
  [0, { codigo: 0, id_comando: 100, nombre: 'DETENER' }],
  [1, { codigo: 1, id_comando: 101, nombre: 'AVANZAR' }],
  [2, { codigo: 2, id_comando: 102, nombre: 'GIRAR_IZQUIERDA' }],
  [3, { codigo: 3, id_comando: 103, nombre: 'RETROCEDER' }],
  [4, { codigo: 4, id_comando: 104, nombre: 'GIRAR_DERECHA' }],
]) };

test('reconoce las tres activaciones naturales y no convierte una orden normal en demo', () => {
  for (const text of ['carrito baila', 'carrito inicia la demo', 'carrito haz una demostración']) {
    assert.equal(detectDemoIntent(text)?.demoId, VOICE_DEMO.id);
  }
  assert.equal(detectDemoIntent('carrito avanza'), null);
  assert.equal(isStopIntent('carrito detente'), true);
});

test('la coreografía es fija, autorizada y no contiene código 7', () => {
  const plan = createVoiceDemoPlan(catalog);
  assert.deepEqual(plan.steps.map(step => step.code), [1, 4, 3, 2, 1, 4]);
  assert.ok(plan.steps.every(step => ![0, 7, 11].includes(step.code)));
  assert.ok(plan.totalMs <= 8000);
});

test('publica cada paso por el transporte existente y detiene entre pasos', async () => {
  const events = []; const states = [];
  const runner = new DemoRunner({
    sendCommand: async ({ command, step }) => events.push(['command', command.codigo, step.order]),
    sendStop: async ({ reason }) => events.push(['stop', reason]),
    onState: state => states.push(state),
    sleep: async () => {},
  });
  const result = await runner.start({ catalog, connected: false });
  assert.deepEqual(events.filter(event => event[0] === 'command').map(event => event[1]), [1, 4, 3, 2, 1, 4]);
  assert.equal(events.filter(event => event[0] === 'stop').length, 6);
  assert.equal(result.completed, true); assert.equal(states.at(-1).phase, 'completed'); assert.equal(runner.active, false);
});

test('DETENER cancela una demo activa y no permite una segunda demo simultánea', async () => {
  let release; let stopCount = 0;
  const runner = new DemoRunner({
    sendCommand: async () => {},
    sendStop: async () => { stopCount += 1; },
    sleep: (ms, signal) => new Promise((resolve, reject) => {
      release = resolve;
      signal.addEventListener('abort', () => { const error = new Error('cancelada'); error.name = 'AbortError'; reject(error); }, { once: true });
    }),
  });
  const first = runner.start({ catalog });
  await new Promise(resolve => setImmediate(resolve));
  await assert.rejects(runner.start({ catalog }), /Ya hay una demostración/);
  await runner.cancel('DETENER'); release?.();
  assert.equal((await first).cancelled, true); assert.equal(stopCount, 1); assert.equal(runner.active, false);
});

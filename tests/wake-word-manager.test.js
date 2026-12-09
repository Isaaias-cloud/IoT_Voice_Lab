import test from 'node:test';
import assert from 'node:assert/strict';
import { extractWakeInstruction, normalizeUtterance, WakeWordManager, WAKE_STATES } from '../assets/js/wake-word-manager.js';

class FakeRecognition {
  static instances = [];
  constructor() { this.startCount = 0; this.stopCount = 0; FakeRecognition.instances.push(this); }
  start() { this.startCount += 1; }
  stop() { this.stopCount += 1; }
}
function harness() {
  const timers = new Map(); let next = 1;
  const schedule = (fn, delay) => { const id = next++; timers.set(id, { fn, delay }); return id; };
  const cancelSchedule = id => timers.delete(id);
  const run = delay => { const found = [...timers.entries()].find(([, timer]) => timer.delay === delay); if (!found) return false; timers.delete(found[0]); found[1].fn(); return true; };
  return { timers, schedule, cancelSchedule, run };
}
function final(recognition, index, text) { const results = []; results[index] = { isFinal: true, 0: { transcript: text } }; recognition.onresult({ resultIndex: index, results }); }

test('reconoce CARRITO como palabra completa', () => {
  assert.equal(normalizeUtterance('¡CARRITO, avanza!'), 'carrito avanza');
  assert.deepEqual(extractWakeInstruction('¡CARRITO, avanza!'), { detected: true, instruction: 'avanza' });
  assert.equal(extractWakeInstruction('carritón avanza').detected, false);
});

test('preserva el contexto global de timers nativos y mantiene la inyección', () => {
  FakeRecognition.instances = []; const h = harness(); const received = [];
  function restrictedSchedule(fn, delay) { if (this !== globalThis) throw new TypeError('Illegal invocation'); return h.schedule(fn, delay); }
  function restrictedCancel(id) { if (this !== globalThis) throw new TypeError('Illegal invocation'); return h.cancelSchedule(id); }
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: restrictedSchedule, cancelSchedule: restrictedCancel, onInstruction: item => received.push(item) });
  manager.enable(); assert.doesNotThrow(() => manager.handleFinal('Carrito avanza', 0)); assert.equal(h.run(800), true); assert.equal(received.length, 1);
});

test('mantiene una instancia, reinicia tras onend y escucha durante interpretación', () => {
  FakeRecognition.instances = []; const h = harness(); const states = [];
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onState: s => states.push(s.state) });
  manager.enable(); const recognition = FakeRecognition.instances[0]; manager.setState(WAKE_STATES.PROCESSING); recognition.onend(); assert.equal(manager.recognition, recognition); h.run(250);
  assert.equal(FakeRecognition.instances.length, 1); assert.equal(recognition.startCount, 2); assert.ok(states.includes(WAKE_STATES.RECOVERING));
});

test('permite capturar DETENER durante una demostración interruptible', () => {
  FakeRecognition.instances = []; const h = harness(); const received = [];
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onInstruction: item => received.push(item) });
  manager.enable(); const recognition = FakeRecognition.instances[0]; manager.setExecuting({ interruptible: true }); final(recognition, 0, 'Carrito detente'); assert.equal(h.run(800), true);
  assert.equal(received[0].sourceText, 'carrito detente');
});

test('onend inmediatamente después de un resultado final no pierde la instrucción', () => {
  FakeRecognition.instances = []; const h = harness(); const received = [];
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onInstruction: item => received.push(item) });
  manager.enable(); const recognition = FakeRecognition.instances[0]; final(recognition, 0, 'Carrito avanza'); recognition.onend(); h.run(250); assert.equal(received.length, 0); assert.equal(h.run(800), true);
  assert.equal(received.length, 1); assert.equal(received[0].sourceText, 'carrito avanza');
});

test('carrito e instrucción en eventos separados sobreviven a un reinicio', () => {
  FakeRecognition.instances = []; const h = harness(); const received = [];
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onInstruction: item => received.push(item) });
  manager.enable(); const recognition = FakeRecognition.instances[0]; final(recognition, 0, 'Carrito'); recognition.onend(); h.run(250); final(recognition, 1, 'avanza'); assert.equal(h.run(800), true);
  assert.equal(received.length, 1); assert.equal(received[0].sourceText, 'carrito avanza');
});

test('los resultados parciales repetidos nunca encolan una instrucción', () => {
  FakeRecognition.instances = []; const h = harness(); const received = [];
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onInstruction: item => received.push(item) });
  manager.enable(); const recognition = FakeRecognition.instances[0]; const result = { isFinal: false, 0: { transcript: 'carrito avanza' } };
  recognition.onresult({ resultIndex: 0, results: [result] }); recognition.onresult({ resultIndex: 0, results: [result] });
  assert.equal(received.length, 0); assert.equal(manager.state, WAKE_STATES.WAITING);
});

test('separa carrito de la instrucción siguiente y finaliza tras 800 ms de silencio', () => {
  FakeRecognition.instances = []; const h = harness(); const received = [];
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onInstruction: item => received.push(item) });
  manager.enable(); const recognition = FakeRecognition.instances[0]; final(recognition, 0, 'Carrito'); final(recognition, 1, 'avanza'); assert.equal(received.length, 0); h.run(800);
  assert.deepEqual(received[0], { instruction: 'avanza', sourceText: 'carrito avanza', mode: 'browser' }); assert.equal(manager.state, WAKE_STATES.PROCESSING);
});

test('descarta un resultado final duplicado y no impone límite de instrucciones', () => {
  FakeRecognition.instances = []; const h = harness(); const received = [];
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onInstruction: item => received.push(item) });
  manager.enable(); const recognition = FakeRecognition.instances[0]; final(recognition, 0, 'Carrito avanza'); final(recognition, 0, 'Carrito avanza'); h.run(800); assert.equal(received.length, 1);
  for (let index = 1; index <= 30; index += 1) { manager.ready(); final(recognition, index, 'Carrito avanza'); assert.equal(h.run(800), true); }
  assert.equal(received.length, 31); assert.equal(manager.enabled, true);
});

test('espera hasta cinco segundos por una instrucción y no emite texto sin activación', () => {
  FakeRecognition.instances = []; const h = harness(); let count = 0;
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onInstruction: () => { count += 1; } });
  manager.enable(); const recognition = FakeRecognition.instances[0]; final(recognition, 0, 'Carrito'); assert.equal(h.run(5000), true); assert.equal(count, 0); assert.equal(manager.state, WAKE_STATES.WAITING);
  final(recognition, 1, 'avanza'); assert.equal(count, 0);
});

test('el tiempo máximo descarta una captura incompleta y nunca queda capturando', () => {
  FakeRecognition.instances = []; const h = harness(); const received = [];
  const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule, onInstruction: item => received.push(item) });
  manager.enable(); const recognition = FakeRecognition.instances[0]; final(recognition, 0, 'Carrito');
  assert.equal(manager.state, WAKE_STATES.LISTENING); assert.equal(h.run(8000), true); assert.equal(received.length, 0); assert.equal(manager.state, WAKE_STATES.WAITING);
});

test('disable evita cualquier reinicio posterior', () => {
  FakeRecognition.instances = []; const h = harness(); const manager = new WakeWordManager({ RecognitionImpl: FakeRecognition, schedule: h.schedule, cancelSchedule: h.cancelSchedule });
  manager.enable(); const recognition = FakeRecognition.instances[0]; recognition.onend(); manager.disable(); assert.equal(h.timers.size, 0); h.run(250); assert.equal(recognition.startCount, 1); assert.equal(manager.state, WAKE_STATES.DISABLED);
});

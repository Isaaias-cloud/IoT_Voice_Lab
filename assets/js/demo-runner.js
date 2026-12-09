export const VOICE_DEMO = Object.freeze({
  id: 'baile-voz-seguro',
  name: 'Baile de voz · secuencia segura',
  steps: Object.freeze([
    Object.freeze({ code: 1, durationMs: 350, pauseMs: 150 }),
    Object.freeze({ code: 4, durationMs: 350, pauseMs: 150 }),
    Object.freeze({ code: 3, durationMs: 350, pauseMs: 150 }),
    Object.freeze({ code: 2, durationMs: 350, pauseMs: 150 }),
    Object.freeze({ code: 1, durationMs: 350, pauseMs: 150 }),
    Object.freeze({ code: 4, durationMs: 350, pauseMs: 150 }),
  ]),
});

const DEMO_TOTAL_LIMIT_MS = 8000;

export function normalizeDemoText(value) {
  return String(value ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .toLocaleLowerCase('es-MX').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
}

export function detectDemoIntent(value) {
  const text = normalizeDemoText(value);
  if (!text) return null;
  if (/\bbaila(?:r)?\b/u.test(text)) return { kind: 'demo', demoId: VOICE_DEMO.id, name: VOICE_DEMO.name };
  if (/\b(?:inicia|iniciar|empieza|empezar|comienza|comenzar)\s+(?:la\s+)?demo\b/u.test(text)) {
    return { kind: 'demo', demoId: VOICE_DEMO.id, name: VOICE_DEMO.name };
  }
  if (/\b(?:haz|hacer)\s+(?:una\s+)?demostracion\b/u.test(text)) {
    return { kind: 'demo', demoId: VOICE_DEMO.id, name: VOICE_DEMO.name };
  }
  return null;
}

export function isStopIntent(value) {
  return /\b(?:detente|detener|para|parar|stop)\b/u.test(normalizeDemoText(value));
}

export function createVoiceDemoPlan(catalog) {
  const steps = VOICE_DEMO.steps.map((step, index) => {
    const command = catalog?.byCode?.get(step.code);
    if (!command) throw new Error(`La demo no puede ejecutarse: falta el código autorizado ${step.code}.`);
    if (step.code === 7 || step.code === 11 || step.code === 0) throw new Error('La demo contiene un código no permitido.');
    return Object.freeze({ ...step, command, order: index + 1 });
  });
  const totalMs = steps.reduce((sum, step) => sum + step.durationMs + step.pauseMs, 0);
  if (steps.length > 8 || totalMs > DEMO_TOTAL_LIMIT_MS) throw new Error('La demo supera los límites temporales locales.');
  return Object.freeze({ ...VOICE_DEMO, steps: Object.freeze(steps), totalMs });
}

function wait(ms, signal, sleep) {
  if (!ms) return Promise.resolve();
  return sleep(ms, signal);
}

function defaultSleep(ms, signal) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) { reject(new DOMException('Demo cancelada', 'AbortError')); return; }
    const timer = globalThis.setTimeout(resolve, ms);
    signal?.addEventListener('abort', () => { globalThis.clearTimeout(timer); reject(new DOMException('Demo cancelada', 'AbortError')); }, { once: true });
  });
}

export class DemoRunner {
  constructor({ sendCommand, sendStop, onState = () => {}, sleep = defaultSleep } = {}) {
    this.sendCommand = sendCommand; this.sendStop = sendStop; this.onState = onState; this.sleep = sleep;
    this.active = false; this.generation = 0; this.abortController = null; this.stopSent = false;
  }

  isCurrent(generation) { return this.active && this.generation === generation && !this.abortController?.signal.aborted; }

  async start({ catalog, connected = false } = {}) {
    if (this.active) throw new Error('Ya hay una demostración en ejecución.');
    const plan = createVoiceDemoPlan(catalog); const generation = ++this.generation;
    this.active = true; this.stopSent = false; this.abortController = new AbortController();
    const signal = this.abortController.signal;
    this.onState({ active: true, phase: 'started', name: plan.name, demoId: plan.id, step: 0, total: plan.steps.length });
    try {
      for (const step of plan.steps) {
        if (!this.isCurrent(generation)) return { cancelled: true };
        this.onState({ active: true, phase: 'command', name: plan.name, demoId: plan.id, step: step.order, total: plan.steps.length, command: step.command.nombre || `código ${step.code}` });
        await this.sendCommand({ command: step.command, step, total: plan.steps.length, connected: Boolean(connected), signal });
        if (!this.isCurrent(generation)) return { cancelled: true };
        await wait(step.durationMs, signal, this.sleep);
        if (!this.isCurrent(generation)) return { cancelled: true };
        await this.sendStop({ reason: 'pausa-demo', signal });
        this.onState({ active: true, phase: 'pause', name: plan.name, demoId: plan.id, step: step.order, total: plan.steps.length });
        await wait(step.pauseMs, signal, this.sleep);
      }
      if (this.isCurrent(generation)) this.onState({ active: false, phase: 'completed', name: plan.name, demoId: plan.id, step: plan.steps.length, total: plan.steps.length });
      return { completed: true, demoId: plan.id };
    } catch (error) {
      if (error?.name === 'AbortError' || !this.isCurrent(generation)) return { cancelled: true };
      this.active = false;
      if (!this.stopSent) { this.stopSent = true; try { await this.sendStop({ reason: 'error', signal }); } catch {} }
      this.onState({ active: false, phase: 'error', name: plan.name, demoId: plan.id, error: error.message });
      throw error;
    } finally {
      if (this.generation === generation) { this.active = false; this.abortController = null; }
    }
  }

  async cancel(reason = 'cancelada') {
    if (!this.active) return false;
    this.generation += 1; this.active = false; this.abortController?.abort();
    try {
      if (!this.stopSent) { this.stopSent = true; await this.sendStop({ reason }); }
    } finally {
      this.onState({ active: false, phase: 'cancelled', reason });
      this.abortController = null;
    }
    return true;
  }
}

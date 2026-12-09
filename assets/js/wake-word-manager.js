export const WAKE_STATES = Object.freeze({
  DISABLED: 'MICROFONO_DESACTIVADO', WAITING: 'ESPERANDO_CARRITO',
  LISTENING: 'CAPTURANDO_INSTRUCCION', PROCESSING: 'INTERPRETANDO', PENDING: 'INTERPRETANDO',
  EXECUTING: 'EJECUTANDO', RECOVERING: 'RECUPERANDO_ESCUCHA', ERROR: 'ERROR',
});

export function normalizeUtterance(value) {
  return String(value ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .toLocaleLowerCase('es-MX').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
}

export function extractWakeInstruction(value) {
  const text = normalizeUtterance(value);
  const match = /(?:^|\s)carrito(?=\s|$)/u.exec(text);
  if (!match) return { detected: false, instruction: '' };
  const start = (match.index || 0) + match[0].length;
  return { detected: true, instruction: text.slice(start).trim() };
}

export class WakeWordManager {
  constructor({
    RecognitionImpl = globalThis.SpeechRecognition || globalThis.webkitSpeechRecognition,
    onState = () => {}, onTranscript = () => {}, onCapture = () => {}, onInstruction = () => {},
    onInfo = () => {}, onError = () => {}, onDiagnostic = () => {}, schedule = setTimeout, cancelSchedule = clearTimeout,
    silenceMs = 800, activationWaitMs = 5000, maxCaptureMs = 8000, restartDelayMs = 250, finalDedupMs = 2000,
  } = {}) {
    this.RecognitionImpl = RecognitionImpl; this.onState = onState; this.onTranscript = onTranscript;
    this.onCapture = onCapture; this.onInstruction = onInstruction; this.onInfo = onInfo; this.onError = onError; this.onDiagnostic = onDiagnostic;
    const scheduleImpl = schedule ?? globalThis.setTimeout; const cancelScheduleImpl = cancelSchedule ?? globalThis.clearTimeout;
    // Native browser timers require the Window/Worker global as `this`. The wrapper
    // keeps injected test timers intact while preventing Illegal invocation in Chrome.
    this.schedule = (...args) => scheduleImpl.apply(globalThis, args);
    this.cancelSchedule = (...args) => cancelScheduleImpl.apply(globalThis, args);
    this.silenceMs = silenceMs; this.activationWaitMs = activationWaitMs;
    this.maxCaptureMs = maxCaptureMs; this.restartDelayMs = restartDelayMs; this.finalDedupMs = finalDedupMs;
    this.recognition = null; this.enabled = false; this.mode = 'unavailable'; this.state = WAKE_STATES.DISABLED;
    this.captureParts = []; this.captureSource = []; this.captureActive = false; this.captureStartedAt = 0;
    this.activationTimer = null; this.silenceTimer = null; this.captureDeadlineTimer = null; this.restartTimer = null;
    this.recentFinals = new Map(); this.starting = false; this.interruptible = false;
  }
  setState(state, details = {}) { this.state = state; this.onState({ state, mode: this.mode, ...details }); }
  diagnose(event, details = {}) { this.onDiagnostic({ event, ...details }); }
  clearTimer(name) { if (this[name] !== null) this.cancelSchedule(this[name]); this[name] = null; }
  clearCaptureTimers() { this.clearTimer('activationTimer'); this.clearTimer('silenceTimer'); this.clearTimer('captureDeadlineTimer'); }
  resetCapture() { this.captureParts = []; this.captureSource = []; this.captureActive = false; this.captureStartedAt = 0; this.clearCaptureTimers(); }

  enable() {
    if (this.enabled) return { mode: this.mode };
    this.enabled = true; this.recentFinals.clear(); this.resetCapture();
    if (typeof this.RecognitionImpl !== 'function') {
      this.mode = 'unavailable'; this.setState(WAKE_STATES.ERROR, { reason: 'SpeechRecognition no disponible' });
      this.onInfo('Este navegador no ofrece reconocimiento de voz continuo. Usa un navegador compatible.'); return { mode: this.mode };
    }
    this.mode = 'browser'; this.createRecognition(); this.setState(WAKE_STATES.WAITING);
    this.onInfo('Escucha continua activa. Di “carrito” y después una instrucción.'); return { mode: this.mode };
  }

  createRecognition() {
    if (this.recognition) return this.recognition;
    const recognition = new this.RecognitionImpl(); this.recognition = recognition;
    recognition.lang = 'es-MX'; recognition.continuous = true; recognition.interimResults = true; recognition.maxAlternatives = 1;
    recognition.onstart = () => {
      this.diagnose('recognition_started');
      if (this.enabled && this.state === WAKE_STATES.RECOVERING) this.setState(this.captureActive ? WAKE_STATES.LISTENING : WAKE_STATES.WAITING);
    };
    recognition.onresult = event => {
      for (let index = event.resultIndex || 0; index < event.results.length; index += 1) {
        const result = event.results[index]; const text = result?.[0]?.transcript || '';
        if (!text) continue;
        this.onTranscript(text, !result.isFinal);
        this.diagnose(result.isFinal ? 'result_final_received' : 'result_partial_received', { index, chars: text.length });
        if (result?.isFinal) this.handleFinal(text, index);
      }
    };
    recognition.onerror = event => {
      const error = event?.error || 'speech-recognition-error'; this.onError(error); this.diagnose('recognition_error', { reason: error });
      if (['not-allowed', 'service-not-allowed', 'audio-capture'].includes(error)) {
        this.enabled = false; this.clearCaptureTimers(); this.setState(WAKE_STATES.ERROR, { reason: error });
      } else if (this.enabled) this.setState(WAKE_STATES.RECOVERING, { reason: error });
    };
    recognition.onend = () => {
      if (!this.enabled || !this.recognition) return;
      this.diagnose('recognition_restart_scheduled', { capturePending: this.captureActive });
      this.setState(WAKE_STATES.RECOVERING, { reason: 'motor-de-voz-finalizado' }); this.scheduleRestart();
    };
    this.startRecognition(); return recognition;
  }
  startRecognition() {
    if (!this.enabled || !this.recognition || this.starting) return; this.starting = true;
    try { this.recognition.start(); }
    catch (error) { this.onError(error?.message || 'speech-recognition-start-error'); this.diagnose('recognition_start_error'); if (this.enabled) this.scheduleRestart(); }
    finally { this.starting = false; }
  }
  scheduleRestart() {
    if (!this.enabled || this.restartTimer !== null) return;
    this.restartTimer = this.schedule(() => { this.restartTimer = null; if (this.enabled && this.recognition) this.startRecognition(); }, this.restartDelayMs);
  }
  disable() {
    this.enabled = false; this.clearCaptureTimers(); this.clearTimer('restartTimer');
    const recognition = this.recognition; this.recognition = null; try { recognition?.stop(); } catch {}
    this.resetCapture(); this.setState(WAKE_STATES.DISABLED);
  }
  handleFinal(value, resultIndex = null) {
    if (!this.enabled) return; const normalized = normalizeUtterance(value); if (!normalized) return;
    const key = `${resultIndex ?? 'manual'}:${normalized}`; const now = Date.now(); const previous = this.recentFinals.get(key);
    if (previous !== undefined && now - previous < this.finalDedupMs) return;
    this.recentFinals.set(key, now); if (this.recentFinals.size > 200) this.recentFinals = new Map([...this.recentFinals].slice(-100));
    this.handleTranscript(normalized);
  }
  beginCapture() {
    if (this.captureActive) return;
    this.captureActive = true; this.captureStartedAt = Date.now(); this.setState(WAKE_STATES.LISTENING); this.diagnose('capture_started');
    this.captureDeadlineTimer = this.schedule(() => this.finishCapture('tiempo-maximo-de-captura'), this.maxCaptureMs);
    this.diagnose('capture_max_timer_started', { milliseconds: this.maxCaptureMs });
  }
  handleTranscript(value) {
    if (!this.enabled || !value) return; const text = normalizeUtterance(value); if (!text) return;
    const wake = extractWakeInstruction(text);
    if (!this.captureActive) {
      const canStart = [WAKE_STATES.WAITING, WAKE_STATES.RECOVERING].includes(this.state)
        || (this.state === WAKE_STATES.EXECUTING && this.interruptible);
      if (!canStart || !wake.detected) return;
      this.beginCapture();
      if (wake.instruction) this.addCapture(wake.instruction, text);
      else this.activationTimer = this.schedule(() => this.finishCapture('tiempo-de-activacion-agotado'), this.activationWaitMs);
      return;
    }
    if (![WAKE_STATES.LISTENING, WAKE_STATES.RECOVERING].includes(this.state)) return;
    this.addCapture(wake.detected ? wake.instruction : text, text);
  }
  addCapture(instruction, source) {
    const segment = normalizeUtterance(instruction); if (!segment) return false;
    const previous = this.captureParts[this.captureParts.length - 1];
    if (segment === previous) { this.diagnose('capture_duplicate_ignored', { chars: segment.length }); return false; }
    this.captureParts.push(segment); this.captureSource.push(normalizeUtterance(source)); this.clearTimer('activationTimer');
    if (this.silenceTimer !== null) { this.clearTimer('silenceTimer'); this.diagnose('silence_timer_reset', { chars: segment.length }); }
    this.silenceTimer = this.schedule(() => this.finishCapture('silencio'), this.silenceMs); this.diagnose('silence_timer_started', { milliseconds: this.silenceMs });
    const instructionText = normalizeUtterance(this.captureParts.join(' ')); this.onCapture({ instruction: instructionText, sourceText: normalizeUtterance(`carrito ${instructionText}`) });
    return true;
  }
  finishCapture(reason) {
    this.clearCaptureTimers(); const instruction = normalizeUtterance(this.captureParts.join(' '));
    const sourceText = normalizeUtterance(`carrito ${instruction}`); this.resetCapture();
    if (!instruction) { this.diagnose('capture_discarded', { reason }); this.setState(WAKE_STATES.WAITING, { reason }); return; }
    this.diagnose('capture_finished', { reason, chars: instruction.length }); this.setState(WAKE_STATES.PROCESSING, { reason }); this.onInstruction({ instruction, sourceText, mode: this.mode });
  }
  setProposalPending() { this.setState(WAKE_STATES.PROCESSING); }
  setExecuting({ interruptible = false } = {}) { this.interruptible = Boolean(interruptible); this.setState(WAKE_STATES.EXECUTING); }
  ready() { this.interruptible = false; if (this.enabled) this.setState(WAKE_STATES.WAITING); }
}

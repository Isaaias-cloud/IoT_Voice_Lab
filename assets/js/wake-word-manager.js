export const WAKE_STATES = Object.freeze({
  DISABLED: 'DESACTIVADO', WAITING: 'ESPERANDO_CARRITO', LISTENING: 'ESCUCHANDO_INSTRUCCION',
  PROCESSING: 'PROCESANDO_IA', PENDING: 'PROPUESTA_PENDIENTE', EXECUTING: 'EJECUTANDO_COMANDO_LOGICO', ERROR: 'ERROR',
});

export function normalizeUtterance(value) {
  return String(value ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLocaleLowerCase('es-MX').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
}

export function extractWakeInstruction(value) {
  const text = normalizeUtterance(value);
  const match = /(?:^|\s)carrito(?=\s|$)/u.exec(text);
  if (!match) return { detected: false, instruction: '' };
  const start = (match.index || 0) + match[0].length;
  return { detected: true, instruction: text.slice(start).trim() };
}

export class WakeWordManager {
  constructor({ RecognitionImpl = globalThis.SpeechRecognition || globalThis.webkitSpeechRecognition, onState = () => {}, onTranscript = () => {}, onInstruction = () => {}, onInfo = () => {}, onError = () => {}, schedule = setTimeout, cancelSchedule = clearTimeout } = {}) {
    this.RecognitionImpl = RecognitionImpl; this.onState = onState; this.onTranscript = onTranscript; this.onInstruction = onInstruction; this.onInfo = onInfo; this.onError = onError;
    this.schedule = schedule; this.cancelSchedule = cancelSchedule; this.recognition = null; this.enabled = false; this.mode = 'manual'; this.state = WAKE_STATES.DISABLED; this.instructionTimer = null;
  }
  setState(state, details = {}) { this.state = state; this.onState({ state, mode: this.mode, ...details }); }
  enable() {
    if (this.enabled) return { mode: this.mode };
    this.enabled = true;
    if (typeof this.RecognitionImpl !== 'function') { this.mode = 'manual'; this.setState(WAKE_STATES.WAITING); this.onInfo('Reconocimiento del navegador no disponible; usa grabación manual de la frase completa incluyendo CARRITO.'); return { mode: this.mode }; }
    this.mode = 'browser';
    try {
      const recognition = new this.RecognitionImpl(); this.recognition = recognition; recognition.lang = 'es-MX'; recognition.continuous = true; recognition.interimResults = true;
      recognition.onresult = event => { for (let index = event.resultIndex; index < event.results.length; index += 1) { const result = event.results[index]; const text = result?.[0]?.transcript || ''; this.onTranscript(text, !result.isFinal); if (result.isFinal) this.handleTranscript(text); } };
      recognition.onerror = event => { this.onError(event.error || 'speech-recognition-error'); this.setState(WAKE_STATES.ERROR); };
      recognition.onend = () => { if (this.enabled && [WAKE_STATES.WAITING, WAKE_STATES.LISTENING].includes(this.state)) { try { recognition.start(); } catch {} } };
      recognition.start(); this.setState(WAKE_STATES.WAITING); this.onInfo('Reconocimiento del navegador activo; puede usar un servicio externo del navegador.');
    } catch (error) { this.mode = 'manual'; this.setState(WAKE_STATES.WAITING); this.onInfo('No se pudo iniciar SpeechRecognition; usa grabación manual.'); this.onError(error?.message || 'speech-recognition-start-error'); }
    return { mode: this.mode };
  }
  disable() { this.enabled = false; this.cancelSchedule(this.instructionTimer); this.instructionTimer = null; try { this.recognition?.stop(); } catch {} this.recognition = null; this.setState(WAKE_STATES.DISABLED); }
  handleTranscript(value) {
    if (!this.enabled || !value) return;
    const { detected, instruction } = extractWakeInstruction(value);
    if (this.state === WAKE_STATES.WAITING && !detected) return;
    if (detected) { this.cancelSchedule(this.instructionTimer); this.instructionTimer = null; this.setState(WAKE_STATES.LISTENING); if (instruction) return this.emitInstruction(instruction, value); this.instructionTimer = this.schedule(() => this.setState(WAKE_STATES.WAITING, { reason: 'sin-instruccion' }), 5000); return; }
    if (this.state === WAKE_STATES.LISTENING) return this.emitInstruction(normalizeUtterance(value), value);
  }
  emitInstruction(instruction, sourceText) { if (!instruction) { this.setState(WAKE_STATES.WAITING, { reason: 'instruccion-vacia' }); return; } this.setState(WAKE_STATES.PROCESSING); this.onInstruction({ instruction, sourceText: normalizeUtterance(sourceText), mode: this.mode }); }
  setProposalPending() { this.setState(WAKE_STATES.PENDING); }
  setExecuting() { this.setState(WAKE_STATES.EXECUTING); }
  ready() { if (this.enabled) this.setState(WAKE_STATES.WAITING); }
}

/** Entry point reusable de Voice Lab. No inicia micrófono ni red al importar. */

import { CONFIG } from './config.js';
import { createCatalog } from './command-catalog.js';
import { DemoRunner, detectDemoIntent, isStopIntent } from './demo-runner.js';
import { validateProposal } from './proposal-validator.js';
import { WakeWordManager } from './wake-word-manager.js';

const MODES = new Set(['independent', 'integrated']);

const STATUS_LABELS = Object.freeze({
  MICROFONO_DESACTIVADO: 'Micrófono desactivado',
  ESPERANDO_CARRITO: 'Esperando palabra de activación “carrito”',
  CAPTURANDO_INSTRUCCION: 'Escuchando instrucción',
  INTERPRETANDO: 'Interpretando transcripción',
  EJECUTANDO: 'Ejecutando comando',
  RECUPERANDO_ESCUCHA: 'Recuperando escucha',
  ERROR: 'Error de reconocimiento o permisos',
});

function catalogItems(catalog) {
  if (Array.isArray(catalog?.list)) return catalog.list;
  if (typeof catalog?.list === 'function') return catalog.list();
  if (Array.isArray(catalog?.all)) return catalog.all;
  return [];
}

function catalogFor(adapter, vehicleId) {
  const list = catalogItems(adapter);
  return createCatalog(list.map((item) => ({
    id_comando: item.id_comando ?? item.id,
    codigo: item.codigo ?? item.code,
    nombre: item.nombre ?? item.name,
    activo: item.available !== false,
    id_vehiculo: vehicleId,
  })), vehicleId);
}

function assertIntegrated(services) {
  for (const key of ['sessionContext', 'eventBus', 'controlBroker', 'catalogAdapter', 'modalityManager']) {
    if (!services?.[key]) throw new TypeError(`Voice integrado requiere services.${key}`);
  }
  if (typeof services.voiceInterpreter !== 'function') {
    throw new TypeError('Voice integrado requiere services.voiceInterpreter; el host debe adaptar POST /voice/interpret.');
  }
}

export function createVoiceModule({ mode = 'independent', services = null, independent = {}, options = {} } = {}) {
  if (!MODES.has(mode)) throw new TypeError(`Modo de Voice no soportado: ${mode}`);
  if (mode === 'integrated') assertIntegrated(services);
  const module = {
    mode, mounted: false, active: false, listening: false, root: null, container: null,
    wakeWord: null, demoRunner: null, eventUnsubscribe: null, sessionUnsubscribe: null, generation: 0, catalog: null, vehicleId: null,
    async mount(container) {
      if (this.mounted) return this;
      if (!container?.appendChild || !container?.ownerDocument) throw new TypeError('Voice requiere un contenedor DOM del host.');
      this.container = container;
      this.root = container.ownerDocument.createElement('section');
      this.root.className = 'voice-module';
      const stopButton = mode === 'integrated' ? '' : '<button type="button" data-voice-stop>DETENER</button>';
      this.root.innerHTML = `<button type="button" data-voice-toggle>Activar escucha</button>${stopButton}<p data-voice-state>Micrófono desactivado</p><p data-voice-transcript></p>`;
      container.appendChild(this.root);
      this.vehicleId = mode === 'integrated' ? services.sessionContext.getSelectedVehicleId() : Number(independent.vehicleId ?? 1);
      this.catalog = mode === 'integrated' ? catalogFor(services.catalogAdapter, this.vehicleId) : independent.catalog;
      if (!this.catalog) throw new Error('Voice requiere catálogo vigente.');
      this.wakeWord = new WakeWordManager({
        RecognitionImpl: options.RecognitionImpl,
        onState: (state) => this.setStatus(state.state ?? state),
        onTranscript: (text) => {
          this.root?.querySelector('[data-voice-transcript]')?.replaceChildren(String(text));
          this.setStatus('Transcripción recibida');
        },
        onInstruction: (item) => { void this.executeInstruction(item); },
        onError: (error) => this.setStatus(`Reconocimiento: ${error}`),
        onDiagnostic: (detail) => {
          if (options.debugVoice === true || new URLSearchParams(globalThis.location?.search ?? '').get('debugVoice') === '1') {
            console.debug('[Voice]', detail);
          }
          options.onDiagnostic?.(detail);
        },
        schedule: options.schedule,
        cancelSchedule: options.cancelSchedule,
      });
      this.demoRunner = new DemoRunner({
        sendCommand: ({ command, signal }) => this.publish(command, { signal, source: 'DEMO' }),
        sendStop: ({ signal }) => this.stop('DETENER demo', { signal }),
        onState: (state) => options.onDemoState?.(state),
      });
      this.root.querySelector('[data-voice-toggle]').addEventListener('click', () => this.listening ? this.disableListening() : this.enableListening());
      this.root.querySelector('[data-voice-stop]')?.addEventListener('click', () => { void this.stop('DETENER voz'); });
      if (mode === 'integrated') this.eventUnsubscribe = services.eventBus.subscribe('*', (event) => this.handleHostEvent(event));
      if (mode === 'integrated') this.sessionUnsubscribe = services.sessionContext.subscribe?.((event) => {
        if (event.type === 'catalog_changed' || event.type === 'vehicle_changed') {
          try { this.refreshCatalog(); } catch (error) { this.setStatus(`Catálogo no disponible: ${error.message}`); }
        }
      });
      this.mounted = true;
      return this;
    },
    setStatus(value) {
      const state = typeof value === 'object' ? value.state : value;
      const label = STATUS_LABELS[state] ?? String(value ?? '');
      this.root?.querySelector('[data-voice-state]')?.replaceChildren(label);
      options.onState?.({ state, label, value });
    },
    refreshCatalog() {
      if (mode !== 'integrated') return this.catalog;
      const nextVehicleId = services.sessionContext.getSelectedVehicleId();
      if (!nextVehicleId) throw new Error('No hay vehículo seleccionado.');
      this.vehicleId = Number(nextVehicleId);
      this.catalog = catalogFor(services.catalogAdapter, this.vehicleId);
      return this.catalog;
    },
    async activate(input = {}) {
      if (!this.mounted) throw new Error('Voice debe montarse antes de activarse.');
      if (this.active) return this;
      if (mode === 'integrated' && input?.fromManager !== true) await services.modalityManager.activate('VOZ', { requestedBy: this });
      if (this.active) return this;
      this.active = true; this.setStatus('Activo; micrófono apagado'); return this;
    },
    enableListening() {
      if (!this.active) throw new Error('Voice no está activo.');
      this.listening = true; this.wakeWord.enable(); this.setStatus('Escucha activa');
    },
    disableListening() { this.listening = false; this.wakeWord?.disable(); this.setStatus('Micrófono apagado'); },
    async interpret(item, signal, expectedGeneration = this.generation) {
      if (mode !== 'integrated') return independent.interpret?.(item, signal);
      const guard = services.sessionContext.createOperationGuard({ vehicleId: this.vehicleId });
      const proposal = await services.voiceInterpreter({
        text: item.sourceText, provider: options.provider ?? 'groq', vehicleId: this.vehicleId,
        catalog: catalogItems(this.catalog), signal,
      });
      if (!guard.isCurrent() || this.generation !== expectedGeneration) return null;
      return validateProposal(proposal, catalogItems(this.catalog));
    },
    async executeInstruction(item) {
      if (!this.active) return null;
      const generation = ++this.generation;
      const controller = new AbortController();
      const demoIntent = detectDemoIntent(item.sourceText);
      try {
        if (demoIntent) {
          if (mode === 'integrated' && services.modalityManager.getState().active !== 'DEMO') await services.modalityManager.activate('DEMO', { owner: 'VOZ' });
          try {
            return await this.demoRunner.start({ catalog: this.catalog, connected: true, signal: controller.signal });
          } finally {
            if (mode === 'integrated' && this.active && services.modalityManager.getState().active === 'DEMO') {
              await services.modalityManager.activate('VOZ', { owner: 'Voice' });
            }
          }
        }
        this.setStatus('Interpretando transcripción');
        const proposal = await this.interpret(item, controller.signal, generation);
        if (generation !== this.generation || !proposal?.valido) {
          if (generation === this.generation) this.setStatus('Comando no reconocido');
          return null;
        }
        const command = this.catalog.byCode.get(proposal.codigo);
        this.setStatus('Comando reconocido');
        const result = await this.publish(command, { durationMs: proposal.duracion_ms, source: 'VOZ', signal: controller.signal });
        if (!result?.cancelled && generation === this.generation) this.setStatus('Comando publicado');
        return result;
      } catch (error) {
        if (generation === this.generation) this.setStatus(error.message);
        return null;
      }
    },
    publish(command, { source = 'VOZ', signal } = {}) {
      const vehicleId = Number(this.vehicleId ?? services?.sessionContext?.getSelectedVehicleId?.());
      if (mode !== 'integrated') return independent.publish?.({ command, vehicleId, source, signal });
      if (source === 'DEMO') return services.controlBroker.publish({ source: 'DEMO', vehicleId, commandId: command.id_comando, code: command.codigo, signal, origin: 'DEMO' });
      return services.controlBroker.publish({ source: 'VOZ', vehicleId, commandId: command.id_comando, code: command.codigo, signal });
    },
    async stop(reason = 'DETENER voz', { signal } = {}) {
      this.generation += 1;
      if (this.demoRunner?.active) {
        await this.demoRunner.cancel(reason);
        return { published: true, delivered: false, demo: true };
      }
      const vehicleId = Number(this.vehicleId ?? services?.sessionContext?.getSelectedVehicleId?.());
      if (mode !== 'integrated') return independent.stop?.({ vehicleId, reason, signal });
      const result = await services.controlBroker.stop({ vehicleId, source: 'VOZ', reason });
      if (!result?.cancelled) this.setStatus('DETENER enviado');
      return result;
    },
    handleHostEvent(event) {
      const eventName = event?.event ?? event?.type ?? event?.payload?.type;
      if (['logout', 'invalidated', 'vehicle_changed'].includes(eventName)) {
        void this.deactivate(`Host: ${eventName}`).catch(() => {});
      }
      if (eventName === 'connectivity_changed' && (event.payload?.state === 'disconnected' || event.payload?.payload?.state === 'disconnected')) {
        void this.stop('WSS desconectado').catch((error) => this.setStatus(`Error de parada: ${error.message}`));
      }
    },
    async deactivate(input = 'Voice desactivado') {
      const reason = typeof input === 'object' ? input.reason ?? 'Voice desactivado' : input;
      if (mode === 'integrated' && input?.fromManager !== true) {
        await services.modalityManager.deactivate('VOZ', reason);
        if (!this.active) return;
      }
      if (!this.active) return;
      this.generation += 1; this.disableListening(); await this.demoRunner?.cancel(reason).catch(() => {});
      this.active = false; this.setStatus('Desactivado');
    },
    async dispose() {
      if (this.active) await this.deactivate('Voice liberado');
      this.eventUnsubscribe?.(); this.eventUnsubscribe = null;
      this.sessionUnsubscribe?.(); this.sessionUnsubscribe = null;
      this.wakeWord?.disable();
      if (this.root?.parentNode) this.root.parentNode.removeChild(this.root);
      this.root = null; this.container = null; this.mounted = false;
    },
  };
  return module;
}

export const createVoiceModuleEntry = createVoiceModule;

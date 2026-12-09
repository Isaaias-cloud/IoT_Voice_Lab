import { CONFIG } from './config.js';
import { ApiClient } from './api-client.js';
import { AuthSession } from './auth-session.js';
import { VoiceAiClient } from './ai-client.js';
import { AudioManager } from './audio-manager.js';
import { AudioVisualizer } from './audio-visualizer.js';
import { EventLog } from './event-log.js';
import { createCatalog, simulatedCatalog } from './command-catalog.js';
import { SimulationAdapter } from './simulation-adapter.js';
import { CommandController } from './command-controller.js';
import { validateProposal } from './proposal-validator.js';
import { WakeWordManager, WAKE_STATES } from './wake-word-manager.js';
import { WsClient } from './ws-client.js';

const $ = id => document.getElementById(id);
const log = new EventLog({ list: $('event-log') });
let localMode = false;
let remote = false;
let armed = false;
let deviceConnected = false;
let selectedVehicle = 1;
let catalog = simulatedCatalog(1);
let controller;
let audio;
let wakeWord;
let processingGeneration = 0;

const api = new ApiClient({
  token: () => session.accessToken,
  enabled: false,
  onTrace: event => {
    $('rest-value').textContent = `${event.method} ${event.path} · HTTP ${event.status}`;
    log.add('info', 'REST', { path: event.path, status: event.status });
  },
});
const session = new AuthSession({ api, onChange: () => {} });
api.onUnauthorized = () => session.refresh();
const ai = new VoiceAiClient({ token: () => session.accessToken, enabled: false });
const simulation = new SimulationAdapter({
  onLifecycle: result => {
    $('rest-value').textContent = 'Simulación local · sin escritura';
    log.add('info', 'Comando lógico simulado', result);
  },
});
const ws = new WsClient({
  vehicleId: selectedVehicle,
  token: () => session.accessToken,
  onState: state => {
    $('wss-status').textContent = state;
    if (['error', 'disconnected'].includes(state)) { armed = false; $('arm-control').checked = false; }
  },
  onEvent: event => {
    $('event-value').textContent = event.event;
    $('delivery-value').textContent = event.estado_entrega || '—';
    if (event.event === 'device_connected') { deviceConnected = true; armed = false; $('arm-control').checked = false; }
    if (event.event === 'device_disconnected') deviceConnected = false;
    log.add('info', 'Evento WSS', event);
  },
});

function setWakeUi({ state, mode, reason } = {}) {
  if (state) $('wake-state').textContent = `${state}${reason ? ` · ${reason}` : ''}`;
  if (mode) $('wake-mode').textContent = mode === 'browser'
    ? 'Detección: SpeechRecognition del navegador; puede usar un servicio externo del navegador.'
    : 'Detección: grabación manual de una frase completa, validada por el servicio auxiliar.';
  $('wake-btn').textContent = wakeWord?.enabled ? '⏹ Deshabilitar escucha' : '🎙 Habilitar escucha';
}

function updateProviderUi() {
  $('provider-warning').textContent = $('provider').value === 'gemini'
    ? 'Gemini es alternativo; su disponibilidad gratuita no está garantizada.'
    : 'Groq es el proveedor predeterminado.';
}

function showApp(label) {
  $('auth-screen').classList.add('d-none');
  $('app-screen').classList.remove('d-none');
  $('user-label').textContent = label;
  $('vehicle-label').textContent = localMode ? 'Simulación local: no se envían comandos.' : `Vehículo seleccionado: ${selectedVehicle}`;
  controller = new CommandController({ api, simulation, catalog, vehicleId: selectedVehicle, getState: () => ({ armed, remote, deviceConnected }), log });
  $('provider').value = CONFIG.defaultProvider;
  updateProviderUi();
  setWakeUi({ state: WAKE_STATES.DISABLED, mode: 'manual' });
}

async function loadVehicles() {
  const vehicles = await api.vehicles();
  if (!vehicles.length) throw new Error('La sesión no tiene vehículos autorizados.');
  selectedVehicle = Number(vehicles[0].id_vehiculo);
  catalog = createCatalog(await api.catalog(selectedVehicle), selectedVehicle);
  controller.setCatalog(catalog);
  $('vehicle-select').replaceChildren(...vehicles.map(vehicle => {
    const option = document.createElement('option'); option.value = vehicle.id_vehiculo; option.textContent = vehicle.vehiculo_nombre || `Vehículo ${vehicle.id_vehiculo}`; return option;
  }));
  $('vehicle-select').value = String(selectedVehicle);
  $('vehicle-label').textContent = `Vehículo seleccionado: ${selectedVehicle}`;
  ws.setVehicle(selectedVehicle);
}

async function refreshDiagnostics() {
  try { await api.health(); $('api-status').textContent = 'Disponible'; } catch { $('api-status').textContent = 'No disponible'; }
  try { await api.healthDb(); $('rds-status').textContent = 'Conectado'; } catch { $('rds-status').textContent = 'No disponible'; }
}

async function remoteLogin(event) {
  event.preventDefault();
  try {
    api.enabled = true;
    const profile = await session.login($('email').value, $('password').value);
    ai.enabled = true;
    $('auth-status').textContent = 'Sesión iniciada';
    showApp(profile.nombre || profile.email);
    await loadVehicles();
    await refreshDiagnostics();
  } catch (error) {
    api.enabled = false; ai.enabled = false; $('auth-status').textContent = error.message; log.add('error', 'Inicio de sesión fallido');
  }
}

function localLogin() {
  localMode = true; remote = false; ai.enabled = false;
  $('api-status').textContent = 'Modo local'; $('rds-status').textContent = 'No aplica'; $('wss-status').textContent = 'No aplica';
  $('vehicle-select').replaceChildren(Object.assign(document.createElement('option'), { value: '1', textContent: 'Excavadora IoT (simulada)' }));
  showApp('Modo local sin sesión remota');
}

function displayProposal(raw, proposal, latency) {
  $('proposal-json').textContent = JSON.stringify({ ...raw, ...proposal }, null, 2);
  $('proposal-latency').textContent = `${latency} ms IA`;
  $('transcript-value').textContent = proposal.transcripcion;
  $('confirm-btn').disabled = !proposal.valido || $('command-mode').value !== 'manual';
  $('cancel-proposal-btn').disabled = !proposal.valido;
  $('ai-status').textContent = proposal.valido ? 'Disponible' : 'Rechazó propuesta';
}

async function handleProposal(raw, provider, sourceText, start, generation) {
  if (generation !== processingGeneration) return;
  const proposal = validateProposal(raw, catalog.list);
  displayProposal(raw, proposal, Math.round(performance.now() - start));
  if (!proposal.valido) { wakeWord.ready(); log.add('warn', 'Propuesta rechazada', { provider }); return; }
  controller.setProposal(proposal); wakeWord.setProposalPending();
  log.add('info', 'Propuesta semántica recibida', { provider, sourceText, codigo: proposal.codigo });
  if ($('command-mode').value === 'direct') {
    wakeWord.setExecuting(); $('recording-status').textContent = 'Control directo: enviando una sola propuesta…';
    try {
      const result = await controller.confirm();
      if (generation !== processingGeneration) return;
      $('rest-value').textContent = result.simulated ? 'Simulación local · sin escritura' : 'HTTP 201';
      log.add('info', 'Control directo completado', result);
    } catch (error) { log.add('error', error.message); }
    wakeWord.ready();
  }
}

async function processTextInstruction({ sourceText, provider }) {
  const generation = ++processingGeneration;
  wakeWord.setState(WAKE_STATES.PROCESSING);
  $('recording-status').textContent = 'Interpretando con IA…'; $('ai-status').textContent = 'Procesando';
  const start = performance.now();
  try {
    const raw = await ai.interpretText(sourceText, provider, selectedVehicle);
    await handleProposal(raw, provider, sourceText, start, generation);
  } catch (error) { if (generation === processingGeneration) { $('ai-status').textContent = 'Error'; $('recording-status').textContent = error.message; wakeWord.setState(WAKE_STATES.ERROR); log.add('error', 'Interpretación fallida'); } }
}

async function finishManualRecording(state, blob) {
  $('cancel-record-btn').disabled = true; $('record-btn').textContent = 'Grabar frase completa';
  if (state === 'cancelled') { $('recording-status').textContent = 'Grabación cancelada'; return; }
  if (!blob || blob.size === 0) { $('recording-status').textContent = 'Grabación vacía'; return; }
  if (blob.size > CONFIG.maxAudioBytes) { $('recording-status').textContent = 'El audio supera 2 MiB'; return; }
  if (localMode) { $('recording-status').textContent = 'Modo local: no hay proveedor IA configurado en esta sesión.'; log.add('info', 'Audio capturado sin transmisión', { bytes: blob.size }); return; }
  const generation = ++processingGeneration; wakeWord.setState(WAKE_STATES.PROCESSING); $('recording-status').textContent = 'Transcribiendo e interpretando con IA…'; $('ai-status').textContent = 'Procesando';
  const start = performance.now();
  try { const provider = $('provider').value; const raw = await ai.interpret(blob, provider, selectedVehicle); await handleProposal(raw, provider, '[audio completo]', start, generation); }
  catch (error) { if (generation === processingGeneration) { $('ai-status').textContent = 'Error'; $('recording-status').textContent = error.message; wakeWord.setState(WAKE_STATES.ERROR); log.add('error', 'Interpretación de audio fallida'); } }
}

async function confirm() {
  try { wakeWord.setExecuting(); const result = await controller.confirm(); $('rest-value').textContent = result.simulated ? 'Simulación local · sin escritura' : 'HTTP 201'; $('confirm-btn').disabled = true; wakeWord.ready(); log.add('info', 'Confirmación manual completada', result); }
  catch (error) { wakeWord.setState(WAKE_STATES.ERROR); log.add('error', error.message); }
}

async function stop() {
  processingGeneration += 1; wakeWord?.setState(WAKE_STATES.EXECUTING); controller.cancelProposal();
  try { const result = await controller.stop(); $('proposal-json').textContent = 'DETENER ejecutado como acción independiente.'; $('confirm-btn').disabled = true; $('cancel-proposal-btn').disabled = true; log.add('info', 'DETENER enviado', result); }
  catch (error) { log.add('error', error.message); }
  if (wakeWord?.enabled) wakeWord.ready();
}

audio = new AudioManager({
  visualizer: new AudioVisualizer($('waveform')),
  onTick: milliseconds => { $('recording-timer').textContent = `00:${String(Math.min(8, Math.floor(milliseconds / 1000))).padStart(2, '0')}`; },
  onState: (state, blob) => { if (state === 'recording') { $('recording-status').textContent = 'Grabando frase completa; incluye CARRITO…'; $('record-btn').textContent = 'Finalizar grabación'; $('cancel-record-btn').disabled = false; } else finishManualRecording(state, blob); },
});

wakeWord = new WakeWordManager({
  onState: details => setWakeUi(details),
  onTranscript: (text, interim) => { if (interim) $('recording-status').textContent = `Te escucho… ${text}`; },
  onInfo: message => { $('recording-status').textContent = message; log.add('info', message); },
  onError: error => log.add('warn', 'Reconocimiento de activación', { error }),
  onInstruction: payload => processTextInstruction({ sourceText: `carrito ${payload.instruction}`, provider: $('provider').value }),
});

$('login-form').addEventListener('submit', remoteLogin);
$('local-mode-btn').addEventListener('click', localLogin);
$('wake-btn').addEventListener('click', () => { if (wakeWord.enabled) wakeWord.disable(); else wakeWord.enable(); });
$('record-btn').addEventListener('click', () => {
  if (wakeWord.enabled && wakeWord.mode === 'browser') { $('recording-status').textContent = 'La escucha del navegador ya está activa; no mezcles MediaRecorder con SpeechRecognition.'; return; }
  if (audio.recorder) audio.stop(); else audio.start().catch(error => { $('recording-status').textContent = error.message; log.add('error', 'No se pudo iniciar el micrófono'); });
});
$('cancel-record-btn').addEventListener('click', () => audio.cancel());
$('confirm-btn').addEventListener('click', confirm);
$('cancel-proposal-btn').addEventListener('click', () => { processingGeneration += 1; controller.cancelProposal(); wakeWord.ready(); $('confirm-btn').disabled = true; $('cancel-proposal-btn').disabled = true; $('proposal-json').textContent = 'Propuesta cancelada.'; });
$('stop-btn').addEventListener('click', stop);
$('clear-log-btn').addEventListener('click', () => log.clear());
$('logout-btn').addEventListener('click', async () => { wakeWord.disable(); ws.disconnect(); await session.logout(); location.reload(); });
$('remote-mode').addEventListener('change', event => { remote = event.target.checked && !localMode; api.enabled = !localMode; ai.enabled = !localMode; $('device-status').textContent = remote ? 'Dispositivo: se requiere verificación remota' : 'Dispositivo: sin transporte remoto'; if (remote) ws.connect(); else ws.disconnect(); });
$('arm-control').addEventListener('change', event => { armed = event.target.checked && !deviceConnected; if (deviceConnected) event.target.checked = false; });
$('provider').addEventListener('change', () => { updateProviderUi(); log.add('info', 'Proveedor seleccionado', { provider: $('provider').value }); });
$('command-mode').addEventListener('change', event => { if (event.target.value === 'direct') log.add('warn', 'Control directo habilitado; requiere escucha explícita y armado.'); $('confirm-btn').disabled = event.target.value === 'direct' || !controller?.pending?.valido; });
$('vehicle-select').addEventListener('change', async event => { if (localMode) return; try { selectedVehicle = Number(event.target.value); catalog = createCatalog(await api.catalog(selectedVehicle), selectedVehicle); controller.setCatalog(catalog); ws.setVehicle(selectedVehicle); $('vehicle-label').textContent = `Vehículo seleccionado: ${selectedVehicle}`; } catch (error) { log.add('error', 'No se pudo cambiar el vehículo', { error: error.message }); } });
document.addEventListener('visibilitychange', () => { if (document.hidden && wakeWord.enabled) { wakeWord.disable(); $('recording-status').textContent = 'Escucha deshabilitada al ocultar la página.'; } });

import { CONFIG } from './config.js';
import { ApiClient } from './api-client.js';
import { AuthSession } from './auth-session.js';
import { VoiceAiClient } from './ai-client.js';
import { EventLog } from './event-log.js';
import { createCatalog } from './command-catalog.js';
import { CommandController } from './command-controller.js';
import { validateProposal } from './proposal-validator.js';
import { WakeWordManager, WAKE_STATES } from './wake-word-manager.js';
import { WsClient } from './ws-client.js';
import { initialDeviceState, reduceDeviceState } from './ws-state.js';

const $ = id => document.getElementById(id); const PROVIDER = 'groq'; const log = new EventLog();
let selectedVehicle = null; let vehicles = []; let catalog = { list: [], byCode: new Map() };
let controller = null; let wakeWord = null; let deviceState = initialDeviceState(); let wssConnected = false; let commandQueue = [];
let processing = false; let processingGeneration = 0; let authenticated = false; let wssActivity = [];

const api = new ApiClient({ token: () => session.accessToken, enabled: false, onTrace: () => {} });
const session = new AuthSession({ api });
const ai = new VoiceAiClient({ token: () => session.accessToken, enabled: false });
api.onUnauthorized = async () => { const refreshed = await session.refresh(); if (!refreshed) expireSession(); return refreshed; };
const ws = new WsClient({ vehicleId: 0, token: () => session.accessToken, onState: handleWssTransportState, onEvent: handleWsEvent });

function renderConnectivity() {
  const transportLabel = wssConnected ? 'Conectado' : 'Desconectado';
  setStatus('wss-status', transportLabel); setStatus('device-status', deviceState.status); setStatus('last-wss-event', `Último evento WSS: ${deviceState.lastEvent}`);
  const list = $('wss-events'); if (list) list.replaceChildren(...(wssActivity.length ? wssActivity : ['Sin eventos recibidos.']).map(text => { const item = document.createElement('li'); item.textContent = text; return item; }));
}
function handleWssTransportState(state) {
  wssConnected = state === 'connected';
  if (!wssConnected) deviceState = { ...deviceState, connected: false, ready: false, status: 'desconocido' };
  renderConnectivity();
}
function handleWsEvent(event) {
  deviceState = reduceDeviceState(deviceState, event); addWssActivity(event); renderConnectivity();
  log.add('info', `wss:${event.event || 'evento'}`, { vehicle: event.id_vehiculo, delivered: event.entregado, delivery: event.estado_entrega, valid: event.valido });
  if (event.event === 'nuevo_movimiento') {
    const command = commandFromEvent(event); if (command) setStatus('last-command', command.label);
    setStatus('last-result', event.entregado === true ? 'Publicado mediante WSS; entrega al transporte informada; confirmación física pendiente.' : 'Publicado mediante WSS; comando no entregado al dispositivo.');
  }
  if (event.event === 'estado_ack') setStatus('last-result', event.valido === true ? 'ACK del dispositivo recibido; no prueba movimiento físico.' : 'ACK del dispositivo rechazado.');
}
function commandFromEvent(event) {
  const id = Number(event.id_comando ?? event.registro?.id_comando); const code = Number(event.codigo ?? event.registro?.codigo);
  const item = catalog.list.find(command => (Number.isFinite(id) && Number(command.id_comando) === id) || (Number.isFinite(code) && Number(command.codigo) === code));
  if (!item && !Number.isFinite(id) && !Number.isFinite(code)) return null;
  return { id, code, label: item?.nombre || event.comando || `id_comando ${id}` };
}
function addWssActivity(event) {
  const relevant = new Set(['estado_actual', 'device_connected', 'device_ready', 'device_disconnected', 'nuevo_movimiento', 'estado_ack']);
  if (!relevant.has(event.event)) return;
  const time = new Date().toLocaleTimeString(); const command = commandFromEvent(event); const suffix = command ? ` · ${command.label} (#${command.id})` : '';
  const delivery = event.event === 'nuevo_movimiento' ? (event.entregado === true ? ' · entregado' : ' · no entregado') : event.event === 'estado_ack' ? (event.valido === true ? ' · ACK válido' : ' · ACK rechazado') : '';
  wssActivity = [`${time} · ${event.event}${suffix}${delivery}`, ...wssActivity].slice(0, 5);
}
function setWakeUi({ state, reason } = {}) {
  const labels = { [WAKE_STATES.DISABLED]: 'Micrófono apagado', [WAKE_STATES.WAITING]: 'Esperando la palabra carrito', [WAKE_STATES.LISTENING]: 'Capturando instrucción', [WAKE_STATES.PROCESSING]: 'Interpretando con Groq', [WAKE_STATES.EXECUTING]: 'Ejecutando comando autorizado', [WAKE_STATES.RECOVERING]: 'Recuperando micrófono', [WAKE_STATES.ERROR]: 'Reconocimiento no disponible' };
  if (state) setStatus('wake-state', labels[state] || 'Escuchando');
  const active = wakeWord?.enabled; $('wake-btn').textContent = active ? '⏹ Desactivar escucha' : '🎙 Activar escucha';
  $('listening-indicator').textContent = active ? 'Escucha activa' : 'Micrófono apagado'; $('listening-indicator').classList.toggle('active', Boolean(active));
  $('listening-indicator').classList.toggle('error', state === WAKE_STATES.ERROR);
  if (reason) log.add('info', `wake:${state || 'estado'}`, { reason });
}
function setStatus(id, value) { const element = $(id); if (element) element.textContent = value; }
function showApp(label) { $('auth-screen').classList.add('d-none'); $('app-screen').classList.remove('d-none'); $('user-label').textContent = label; setStatus('ai-status', 'Groq · configurado'); renderConnectivity(); setWakeUi({ state: WAKE_STATES.DISABLED }); }
function showLogin(message = 'Se requiere una sesión autorizada.') { $('app-screen').classList.add('d-none'); $('auth-screen').classList.remove('d-none'); $('auth-status').textContent = message; }
async function loadVehicles() {
  vehicles = await api.vehicles(); if (!vehicles.length) throw new Error('La sesión no tiene vehículos autorizados.');
  selectedVehicle = Number(vehicles[0].id_vehiculo); await loadVehicle(selectedVehicle);
  $('vehicle-select').replaceChildren(...vehicles.map(vehicle => { const option = document.createElement('option'); option.value = vehicle.id_vehiculo; option.textContent = vehicle.vehiculo_nombre || `Vehículo ${vehicle.id_vehiculo}`; return option; }));
  $('vehicle-select').value = String(selectedVehicle); $('vehicle-label').textContent = `Vehículo autorizado: ${vehicles[0].vehiculo_nombre || selectedVehicle}`;
}
async function loadVehicle(vehicleId) {
  selectedVehicle = Number(vehicleId); catalog = createCatalog(await api.catalog(selectedVehicle), selectedVehicle);
  if (controller) { controller.setCatalog(catalog); controller.setVehicle(selectedVehicle); }
  deviceState = initialDeviceState(); wssActivity = []; ws.setVehicle(selectedVehicle); renderConnectivity();
}
async function refreshDiagnostics() {
  try { await api.health(); setStatus('api-status', 'Disponible'); } catch { setStatus('api-status', 'No disponible'); }
  try { await api.healthDb(); setStatus('rds-status', 'Conectado'); } catch { setStatus('rds-status', 'No disponible'); }
  setStatus('ai-status', 'Groq · configurado');
}
async function remoteLogin(event) {
  event.preventDefault(); setStatus('auth-status', 'Iniciando sesión…');
  try {
    api.enabled = true; const profile = await session.login($('email').value, $('password').value); authenticated = true; ai.enabled = true;
    controller = new CommandController({ api, catalog, vehicleId: selectedVehicle, getState: () => ({ remote: authenticated, armed: true, deviceConnected: deviceState.connected }), log });
    showApp(profile.nombre || profile.email); await loadVehicles(); await refreshDiagnostics(); ws.connect();
  } catch (error) { api.enabled = false; ai.enabled = false; authenticated = false; setStatus('auth-status', error.message || 'No se pudo iniciar sesión.'); }
}
function expireSession() { if (!authenticated) return; authenticated = false; processingGeneration += 1; commandQueue = []; wakeWord?.disable(); ai.enabled = false; api.enabled = false; ws.disconnect(); showLogin('La sesión expiró. Inicia sesión de nuevo.'); }

function displayInstruction(text) { setStatus('transcript-value', text); setStatus('last-instruction', text); }
function displayResult(proposal, result) {
  const name = catalog.byCode.get(proposal.codigo)?.nombre || `código ${proposal.codigo}`; setStatus('last-command', name);
  const accepted = result?.entregado === false ? 'Enviado al backend; entrega no reportada.' : 'Enviado al backend; esperando publicación WSS.';
  setStatus('last-result', accepted); setStatus('recording-status', proposal.codigo === CONFIG.stopCode ? 'DETENER enviado.' : 'Comando enviado; espera confirmación WSS.');
}
async function executeInstruction(item, generation) {
  if (generation !== processingGeneration || !authenticated) return;
  wakeWord.setState(WAKE_STATES.PROCESSING); setStatus('recording-status', 'Interpretando con Groq…'); setStatus('ai-status', 'Groq · interpretando'); log.add('info', 'voice_ai_request', { chars: item.sourceText.length, provider: PROVIDER, vehicle: selectedVehicle });
  let raw; try { raw = await ai.interpretText(item.sourceText, PROVIDER, selectedVehicle); log.add('info', 'voice_ai_response', { hasProposal: Boolean(raw && typeof raw === 'object'), vehicle: selectedVehicle }); } catch (error) { if (generation === processingGeneration) { setStatus('ai-status', 'Groq · error'); setStatus('recording-status', error.message); wakeWord.setState(WAKE_STATES.ERROR); log.add('error', 'voice_ai_error'); } return; }
  if (generation !== processingGeneration) return;
  const proposal = validateProposal(raw, catalog.list);
  log.add('info', 'voice_ai_validation', { valid: Boolean(proposal?.valido), code: proposal?.codigo ?? null });
  displayInstruction(item.sourceText);
  if (!proposal?.valido) { setStatus('ai-status', 'Groq · respuesta rechazada'); setStatus('last-command', 'No identificado'); setStatus('last-result', 'Instrucción no válida o ambigua; no se envió comando.'); wakeWord.ready(); return; }
  const commandName = catalog.byCode.get(proposal.codigo)?.nombre || `código ${proposal.codigo}`;
  setStatus('ai-status', 'Groq · interpretación verificada'); setStatus('last-command', commandName); setStatus('last-result', 'Interpretado correctamente; ejecución pendiente.'); controller.setProposal(proposal);
  if (proposal.codigo !== CONFIG.stopCode && !deviceState.connected) { setStatus('recording-status', 'Escuchando; el dispositivo no está disponible según WSS.'); setStatus('last-result', 'Interpretado correctamente; ejecución bloqueada por dispositivo desconectado o sin estado WSS.'); log.add('warn', 'voice_execution_blocked', { code: proposal.codigo, device: deviceState.status }); wakeWord.ready(); return; }
  wakeWord.setExecuting(); setStatus('recording-status', 'Ejecutando comando autorizado…');
  log.add('info', 'voice_execution_decision', { execute: true, code: proposal.codigo, device: deviceState.status });
  try { const result = await controller.confirm(); if (generation !== processingGeneration) return; displayResult(proposal, result); }
  catch (error) { if (generation === processingGeneration) { setStatus('last-result', error.message); setStatus('recording-status', 'No se ejecutó el comando.'); wakeWord.setState(WAKE_STATES.ERROR); } return; }
  wakeWord.ready();
}
async function processQueue() {
  if (processing) return; processing = true;
  try { while (commandQueue.length && authenticated) { const item = commandQueue.shift(); await executeInstruction(item, processingGeneration); } }
  finally { processing = false; if (authenticated && wakeWord?.enabled && wakeWord.state !== WAKE_STATES.ERROR) wakeWord.ready(); }
}
function enqueueInstruction(item) { if (!authenticated || !ai.enabled) return; commandQueue.push(item); displayInstruction(item.sourceText); log.add('info', 'voice_instruction_queued', { chars: item.sourceText.length }); processQueue(); }
async function stop() {
  processingGeneration += 1; commandQueue = []; controller?.cancelProposal(); if (!authenticated || !controller) return;
  wakeWord.setExecuting(); setStatus('recording-status', 'Enviando DETENER…');
  try { const result = await controller.stop(); setStatus('last-command', 'DETENER'); setStatus('last-result', result?.entregado === true ? 'DETENER entregado al transporte.' : 'DETENER publicado; confirmación pendiente.'); }
  catch (error) { setStatus('last-result', error.message); }
  if (wakeWord.enabled) wakeWord.ready();
}

wakeWord = new WakeWordManager({
  onState: setWakeUi,
  onTranscript: (text, interim) => { setStatus('transcript-value', text); if (interim) setStatus('recording-status', 'Escuchando…'); },
  onCapture: capture => { if (capture.instruction) { displayInstruction(capture.sourceText); setStatus('recording-status', 'Instrucción reconocida; esperando silencio…'); } },
  onDiagnostic: details => log.add('info', `voice_${details.event}`, details),
  onInfo: message => setStatus('recording-status', message), onError: error => setStatus('recording-status', `Reconocimiento: ${error}`),
  onInstruction: enqueueInstruction,
});

$('login-form').addEventListener('submit', remoteLogin);
$('wake-btn').addEventListener('click', () => { if (wakeWord.enabled) wakeWord.disable(); else if (authenticated) wakeWord.enable(); });
$('stop-btn').addEventListener('click', stop);
$('logout-btn').addEventListener('click', async () => { wakeWord.disable(); ws.disconnect(); try { await session.logout(); } finally { authenticated = false; api.enabled = false; ai.enabled = false; showLogin('Sesión cerrada.'); } });
$('vehicle-select').addEventListener('change', async event => { try { wakeWord.disable(); await loadVehicle(Number(event.target.value)); $('vehicle-label').textContent = `Vehículo autorizado: ${event.target.selectedOptions[0]?.textContent || event.target.value}`; } catch (error) { setStatus('last-result', error.message); } });

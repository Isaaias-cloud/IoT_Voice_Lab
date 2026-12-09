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

const $ = id => document.getElementById(id); const PROVIDER = 'groq'; const log = new EventLog();
let selectedVehicle = null; let vehicles = []; let catalog = { list: [], byCode: new Map() };
let controller = null; let wakeWord = null; let deviceConnected = false; let commandQueue = [];
let processing = false; let processingGeneration = 0; let authenticated = false;

const api = new ApiClient({ token: () => session.accessToken, enabled: false, onTrace: () => {} });
const session = new AuthSession({ api });
const ai = new VoiceAiClient({ token: () => session.accessToken, enabled: false });
api.onUnauthorized = async () => { const refreshed = await session.refresh(); if (!refreshed) expireSession(); return refreshed; };
const ws = new WsClient({ vehicleId: 0, token: () => session.accessToken, onState: state => { $('wss-status').textContent = state; if (state !== 'connected') setDevice(false, 'WSS sin conexión'); }, onEvent: handleWsEvent });

function setDevice(connected, message = null) { deviceConnected = Boolean(connected); $('device-status').textContent = message || (deviceConnected ? 'Dispositivo disponible' : 'Dispositivo no disponible'); }
function setWakeUi({ state, reason } = {}) {
  if (state) $('wake-state').textContent = `${state}${reason ? ` · ${reason}` : ''}`;
  const active = wakeWord?.enabled; $('wake-btn').textContent = active ? '⏹ Desactivar escucha' : '🎙 Activar escucha';
  $('listening-indicator').textContent = active ? 'Escucha activa' : 'Micrófono apagado'; $('listening-indicator').classList.toggle('active', Boolean(active));
  $('listening-indicator').classList.toggle('error', state === WAKE_STATES.ERROR);
}
function setStatus(id, value) { const element = $(id); if (element) element.textContent = value; }
function showApp(label) { $('auth-screen').classList.add('d-none'); $('app-screen').classList.remove('d-none'); $('user-label').textContent = label; setWakeUi({ state: WAKE_STATES.DISABLED }); }
function showLogin(message = 'Se requiere una sesión autorizada.') { $('app-screen').classList.add('d-none'); $('auth-screen').classList.remove('d-none'); $('auth-status').textContent = message; }
function setDeviceFromEvent(event) { if (event.event === 'device_connected') setDevice(true, 'Dispositivo conectado'); if (event.event === 'device_disconnected') setDevice(false, 'Dispositivo desconectado'); setStatus('wss-status', event.event || 'evento recibido'); }
function handleWsEvent(event) { setDeviceFromEvent(event); if (event.estado_entrega) setStatus('last-result', `WSS: ${event.estado_entrega}`); }

async function loadVehicles() {
  vehicles = await api.vehicles(); if (!vehicles.length) throw new Error('La sesión no tiene vehículos autorizados.');
  selectedVehicle = Number(vehicles[0].id_vehiculo); await loadVehicle(selectedVehicle);
  $('vehicle-select').replaceChildren(...vehicles.map(vehicle => { const option = document.createElement('option'); option.value = vehicle.id_vehiculo; option.textContent = vehicle.vehiculo_nombre || `Vehículo ${vehicle.id_vehiculo}`; return option; }));
  $('vehicle-select').value = String(selectedVehicle); $('vehicle-label').textContent = `Vehículo autorizado: ${vehicles[0].vehiculo_nombre || selectedVehicle}`;
}
async function loadVehicle(vehicleId) {
  selectedVehicle = Number(vehicleId); catalog = createCatalog(await api.catalog(selectedVehicle), selectedVehicle);
  if (controller) { controller.setCatalog(catalog); controller.setVehicle(selectedVehicle); }
  ws.setVehicle(selectedVehicle); setDevice(false, 'Esperando evento de dispositivo');
}
async function refreshDiagnostics() {
  try { await api.health(); setStatus('api-status', 'Disponible'); } catch { setStatus('api-status', 'No disponible'); }
  try { await api.healthDb(); setStatus('rds-status', 'Conectado'); } catch { setStatus('rds-status', 'No disponible'); }
  setStatus('ai-status', 'Groq · listo');
}
async function remoteLogin(event) {
  event.preventDefault(); setStatus('auth-status', 'Iniciando sesión…');
  try {
    api.enabled = true; const profile = await session.login($('email').value, $('password').value); authenticated = true; ai.enabled = true;
    controller = new CommandController({ api, catalog, vehicleId: selectedVehicle, getState: () => ({ remote: authenticated, armed: true, deviceConnected }), log });
    showApp(profile.nombre || profile.email); await loadVehicles(); await refreshDiagnostics(); ws.connect();
  } catch (error) { api.enabled = false; ai.enabled = false; authenticated = false; setStatus('auth-status', error.message || 'No se pudo iniciar sesión.'); }
}
function expireSession() { if (!authenticated) return; authenticated = false; processingGeneration += 1; commandQueue = []; wakeWord?.disable(); ai.enabled = false; api.enabled = false; ws.disconnect(); showLogin('La sesión expiró. Inicia sesión de nuevo.'); }

function displayInstruction(text) { setStatus('transcript-value', text); setStatus('last-instruction', text); }
function displayResult(proposal, result) {
  const name = catalog.byCode.get(proposal.codigo)?.nombre || `código ${proposal.codigo}`; setStatus('last-command', name);
  const delivered = result?.entregado === true ? 'publicado y entregado al transporte' : result?.entregado === false ? 'publicado; entrega no confirmada' : 'publicado; confirmación pendiente';
  setStatus('last-result', delivered); setStatus('recording-status', proposal.codigo === CONFIG.stopCode ? 'DETENER enviado.' : 'Comando enviado; espera confirmación WSS.');
}
async function executeInstruction(item, generation) {
  if (generation !== processingGeneration || !authenticated) return;
  wakeWord.setState(WAKE_STATES.PROCESSING); setStatus('recording-status', 'Interpretando con Groq…'); setStatus('ai-status', 'Groq · procesando');
  let raw; try { raw = await ai.interpretText(item.sourceText, PROVIDER, selectedVehicle); } catch (error) { if (generation === processingGeneration) { setStatus('ai-status', 'Groq · error'); setStatus('recording-status', error.message); wakeWord.setState(WAKE_STATES.ERROR); } return; }
  if (generation !== processingGeneration) return;
  const proposal = validateProposal(raw, catalog.list);
  if (!proposal?.valido) { setStatus('ai-status', 'Groq · instrucción rechazada'); setStatus('last-result', 'Instrucción no válida o ambigua; no se envió comando.'); wakeWord.ready(); return; }
  displayInstruction(proposal.transcripcion); controller.setProposal(proposal);
  if (proposal.codigo !== CONFIG.stopCode && !deviceConnected) { setStatus('last-command', 'No enviado'); setStatus('last-result', 'Dispositivo no disponible; no se envió movimiento.'); wakeWord.ready(); return; }
  wakeWord.setExecuting(); setStatus('recording-status', 'Ejecutando comando autorizado…');
  try { const result = await controller.confirm(); if (generation !== processingGeneration) return; setStatus('ai-status', 'Groq · listo'); displayResult(proposal, result); }
  catch (error) { if (generation === processingGeneration) { setStatus('last-result', error.message); setStatus('recording-status', 'No se ejecutó el comando.'); wakeWord.setState(WAKE_STATES.ERROR); } return; }
  wakeWord.ready();
}
async function processQueue() {
  if (processing) return; processing = true;
  try { while (commandQueue.length && authenticated) { const item = commandQueue.shift(); await executeInstruction(item, processingGeneration); } }
  finally { processing = false; if (authenticated && wakeWord?.enabled && wakeWord.state !== WAKE_STATES.ERROR) wakeWord.ready(); }
}
function enqueueInstruction(item) { if (!authenticated || !ai.enabled) return; commandQueue.push(item); displayInstruction(item.sourceText); processQueue(); }
async function stop() {
  processingGeneration += 1; commandQueue = []; controller?.cancelProposal(); if (!authenticated || !controller) return;
  wakeWord.setExecuting(); setStatus('recording-status', 'Enviando DETENER…');
  try { const result = await controller.stop(); setStatus('last-command', 'DETENER'); setStatus('last-result', result?.entregado === true ? 'DETENER entregado al transporte.' : 'DETENER publicado; confirmación pendiente.'); }
  catch (error) { setStatus('last-result', error.message); }
  if (wakeWord.enabled) wakeWord.ready();
}

wakeWord = new WakeWordManager({
  onState: setWakeUi,
  onTranscript: (text, interim) => { setStatus('transcript-value', text); if (interim) setStatus('recording-status', `Escuchando… ${text}`); },
  onInfo: message => setStatus('recording-status', message), onError: error => setStatus('recording-status', `Reconocimiento: ${error}`),
  onInstruction: enqueueInstruction,
});

$('login-form').addEventListener('submit', remoteLogin);
$('wake-btn').addEventListener('click', () => { if (wakeWord.enabled) wakeWord.disable(); else if (authenticated) wakeWord.enable(); });
$('stop-btn').addEventListener('click', stop);
$('logout-btn').addEventListener('click', async () => { wakeWord.disable(); ws.disconnect(); try { await session.logout(); } finally { authenticated = false; api.enabled = false; ai.enabled = false; showLogin('Sesión cerrada.'); } });
$('vehicle-select').addEventListener('change', async event => { try { wakeWord.disable(); await loadVehicle(Number(event.target.value)); $('vehicle-label').textContent = `Vehículo autorizado: ${event.target.selectedOptions[0]?.textContent || event.target.value}`; } catch (error) { setStatus('last-result', error.message); } });

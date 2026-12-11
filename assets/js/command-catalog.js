import { CONFIG } from './config.js';

export function createCatalog(items, vehicleId, { simulated = false } = {}) {
  const list = (Array.isArray(items) ? items : [])
    .filter((item) => Number(item.id_vehiculo ?? vehicleId) === Number(vehicleId)
      && item.activo !== false
      && !CONFIG.blockedCodes.includes(Number(item.codigo)))
    .map((item) => ({
      ...item,
      id_comando: Number(item.id_comando),
      codigo: Number(item.codigo),
      id_vehiculo: Number(vehicleId),
    }));
  if (!list.some((item) => item.codigo === 0)) throw new Error('El catálogo debe contener DETENER');
  return Object.freeze({
    simulated,
    list: Object.freeze(list),
    byCode: new Map(list.map((item) => [item.codigo, item])),
    byId: new Map(list.map((item) => [item.id_comando, item])),
    resolveByCode: (code) => list.find((item) => item.codigo === Number(code)) ?? null,
    resolveById: (id) => list.find((item) => item.id_comando === Number(id)) ?? null,
  });
}

export function simulatedCatalog(vehicleId = 1) {
  return createCatalog(CONFIG.commands
    .filter((command) => !CONFIG.blockedCodes.includes(command.code))
    .map((command) => ({
      id_comando: 9000 + command.code,
      codigo: command.code,
      nombre: command.name,
      activo: true,
      id_vehiculo: vehicleId,
    })), vehicleId, { simulated: true });
}

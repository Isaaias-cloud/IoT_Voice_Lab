export class CommandController {
  constructor({ api, simulation = null, catalog, vehicleId, getState = () => ({}), log = { add() {} } } = {}) {
    this.api = api; this.simulation = simulation; this.catalog = catalog; this.vehicleId = vehicleId;
    this.getState = getState; this.log = log; this.pending = null; this.inflight = false; this.generation = 0;
  }
  setCatalog(catalog) { this.catalog = catalog; }
  setVehicle(vehicleId) { this.vehicleId = Number(vehicleId); }
  cancelProposal() { this.generation += 1; this.pending = null; }
  setProposal(proposal) {
    if (!proposal?.valido || !this.catalog?.byCode.has(proposal.codigo)) throw new Error('Propuesta no autorizada');
    this.pending = { ...proposal, createdAt: Date.now(), generation: this.generation }; return this.pending;
  }
  async confirm() {
    if (this.inflight) throw new Error('Ya hay una solicitud en curso');
    if (!this.pending || Date.now() - this.pending.createdAt > 60000) throw new Error('La propuesta venció');
    const requestGeneration = this.generation; const proposal = this.pending; const command = this.catalog.byCode.get(proposal.codigo);
    this.inflight = true;
    try {
      const state = this.getState();
      if (state.remote && !state.armed) throw new Error('Control no habilitado');
      if (state.remote && !state.wssConnected) throw new Error('WSS no disponible');
      if (!state.remote && !this.simulation) throw new Error('Sesión remota no disponible');
      if (requestGeneration !== this.generation) throw new Error('La propuesta fue invalidada');
      const result = state.remote
        ? await this.api.command(this.vehicleId, { id_comando: command.id_comando, conectado: Boolean(state.deviceConnected), origen: 'VOZ' })
        : await this.simulation.send({ command, durationMs: proposal.duracion_ms, source: 'VOZ' });
      if (state.remote && proposal.codigo !== 0 && result?.entregado === true && !result?.id_ejecucion) {
        throw new Error('El backend informó entrega sin devolver id_ejecucion');
      }
      if (requestGeneration !== this.generation) throw new Error('El resultado fue invalidado');
      this.pending = null; return result;
    } finally { this.inflight = false; }
  }
  async stop() {
    this.generation += 1; const command = this.catalog.byCode.get(0); if (!command) throw new Error('DETENER no está disponible');
    this.pending = null; const state = this.getState();
    if (!state.remote && !this.simulation) throw new Error('Sesión remota no disponible');
    return state.remote
      ? this.api.command(this.vehicleId, { id_comando: command.id_comando, conectado: Boolean(state.deviceConnected), origen: 'DETENER' })
      : this.simulation.send({ command, durationMs: 0, source: 'DETENER' });
  }
}

import test from 'node:test';
import assert from 'node:assert/strict';
import { ApiClient } from '../assets/js/api-client.js';

test('command reutiliza POST REST con JWT y payload del contrato existente', async () => {
  let request;
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (url, options) => {
    request = { url, options };
    return {
      ok: true,
      status: 201,
      text: async () => JSON.stringify({
        message: 'Comando registrado correctamente',
        id_vehiculo: 4,
        id_comando: 11,
        conectado: true,
        origen: 'VOZ',
        entregado: true,
        id_ejecucion: 'exec-test',
      }),
    };
  };
  const api = new ApiClient({
    baseUrl: 'https://api-iot-26.duckdns.org',
    token: () => 'jwt-test',
    enabled: true,
  });

  try {
    await api.command(4, { id_comando: 11, conectado: true, origen: 'VOZ' });
    assert.equal(request.url, 'https://api-iot-26.duckdns.org/vehiculos/4/comando');
    assert.equal(request.options.method, 'POST');
    assert.equal(request.options.headers.Authorization, 'Bearer jwt-test');
    assert.deepEqual(JSON.parse(request.options.body), { id_comando: 11, conectado: true, origen: 'VOZ' });
  } finally {
    globalThis.fetch = originalFetch;
  }
});

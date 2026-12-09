import test from 'node:test';
import assert from 'node:assert/strict';
import { VoiceAiClient } from '../assets/js/ai-client.js';

test('una captura finalizada realiza exactamente una solicitud multipart a voice interpret', async () => {
  const originalFetch = globalThis.fetch; const calls = [];
  try {
    globalThis.fetch = async (url, options) => {
      calls.push({ url, options }); return { ok: true, status: 200, json: async () => ({ valido: true, transcripcion: 'avanza', codigo: 1, duracion_ms: 1000 }) };
    };
    const client = new VoiceAiClient({ enabled: true, token: () => 'jwt-test' });
    const response = await client.interpretText('carrito avanza', 'groq', 4);
    assert.equal(calls.length, 1); assert.match(calls[0].url, /\/voice\/interpret$/); assert.equal(calls[0].options.body.get('text'), 'carrito avanza');
    assert.equal(calls[0].options.body.get('provider'), 'groq'); assert.equal(calls[0].options.body.get('vehicle_id'), '4'); assert.equal(response.codigo, 1);
  } finally { globalThis.fetch = originalFetch; }
});

import test from 'node:test';
import assert from 'node:assert/strict';
import { ApiClient } from '../assets/js/api-client.js';
import { AuthSession } from '../assets/js/auth-session.js';
import { CONFIG } from '../assets/js/config.js';

function response(status, body) {
  return { status, ok: status >= 200 && status < 300, text: async () => JSON.stringify(body) };
}

test('Groq es el proveedor predeterminado y los endpoints mantienen HTTPS/WSS', () => {
  assert.equal(CONFIG.defaultProvider, 'groq');
  assert.equal(new URL(CONFIG.apiBaseUrl).protocol, 'https:');
  assert.equal(new URL(CONFIG.voiceApiBaseUrl).protocol, 'https:');
  assert.equal(new URL(CONFIG.wsBaseUrl).protocol, 'wss:');
});

test('renueva JWT una vez y reintenta la solicitud protegida', async () => {
  const calls = [];
  const originalFetch = globalThis.fetch;
  try {
    globalThis.fetch = async (url, options) => {
      calls.push({ url, options });
      if (String(url).endsWith('/private')) return response(calls.filter(call => String(call.url).endsWith('/private')).length === 1 ? 401 : 200, calls.length === 1 ? { detail: 'expired' } : { ok: true });
      if (String(url).endsWith('/auth/refresh')) return response(200, { access_token: 'new-access', refresh_token: 'new-refresh' });
      return response(200, { ok: true });
    };
    const api = new ApiClient({ enabled: true, token: () => session.accessToken });
    const session = new AuthSession({ api });
    session.tokens = { access_token: 'old-access', refresh_token: 'old-refresh' };
    api.onUnauthorized = () => session.refresh();
    const result = await api.request('/private');
    assert.deepEqual(result, { ok: true });
    assert.equal(session.accessToken, 'new-access');
    assert.equal(session.tokens.refresh_token, 'new-refresh');
    assert.equal(calls.filter(call => String(call.url).endsWith('/private')).length, 2);
    assert.equal(calls.filter(call => String(call.url).endsWith('/auth/refresh')).length, 1);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('una renovación fallida limpia la sesión y no repite indefinidamente', async () => {
  const originalFetch = globalThis.fetch;
  try {
    globalThis.fetch = async url => String(url).endsWith('/auth/refresh')
      ? response(401, { detail: 'invalid refresh' })
      : response(401, { detail: 'expired' });
    const api = new ApiClient({ enabled: true, token: () => session.accessToken });
    const session = new AuthSession({ api });
    session.tokens = { access_token: 'old-access', refresh_token: 'old-refresh' };
    api.onUnauthorized = () => session.refresh();
    await assert.rejects(api.request('/private'), /HTTP 401/);
    assert.equal(session.authenticated, false);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

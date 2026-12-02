import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { once } from 'node:events';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';
import { WebSocket } from 'ws';
import { Store } from './store.mjs';

test('relay authorizes, isolates and forwards paired connections', { timeout: 15_000 }, async (t) => {
  const root = mkdtempSync(join(tmpdir(), 'buro-relay-test-'));
  const path = join(root, 'relay.sqlite');
  const env = { ...process.env, BURO_RELAY_DB: path, BURO_RELAY_BIND: '127.0.0.1', PORT: '0' };
  const processServer = spawn(process.execPath, ['server.mjs'], { env, stdio: ['ignore', 'pipe', 'inherit'] });
  const exited = once(processServer, 'exit');
  const connections = [];
  t.after(async () => {
    for (const ws of connections) {
      ws.on('error', () => {});
      ws.terminate();
    }
    processServer.kill();
    await exited;
    rmSync(root, { recursive: true, force: true });
  });
  const [log] = await Promise.race([
    once(processServer.stdout, 'data'),
    exited.then(([code]) => assert.fail(`Relay exited before listening (${code})`)),
  ]);
  const endpoint = `http://127.0.0.1:${String(log).match(/port (\d+)/)[1]}`;

  async function http(path, status, { method = 'GET', token, body } = {}) {
    const headers = {};
    if (token) headers.Authorization = `Bearer ${token}`;
    if (body) headers['Content-Type'] = 'application/json';
    const response = await fetch(endpoint + path, { method, headers, body: body && JSON.stringify(body) });
    const value = await response.json();
    assert.equal(response.status, status, JSON.stringify(value));
    return value;
  }

  function connect(token) {
    const ws = new WebSocket(endpoint.replace('http', 'ws') + '/v1/connect', {
      headers: token ? { Authorization: `Bearer ${token}` } : {},
    });
    connections.push(ws);
    return ws;
  }

  async function reject(token, status) {
    const ws = connect(token);
    const [, response] = await once(ws, 'unexpected-response');
    assert.equal(response.statusCode, status);
    response.resume();
  }

  function peer(token) {
    const ws = connect(token);
    const received = [];
    ws.on('message', (data, binary) => received.push(binary ? data : JSON.parse(data)));
    return {
      ws,
      async next() {
        while (!received.length) await delay(2);
        return received.shift();
      },
    };
  }

  function hostCode() {
    return JSON.parse(execFileSync(process.execPath, ['admin.mjs', 'issue-host-code'], { env })).code;
  }

  assert.deepEqual(await http('/healthz', 200), { status: 'ok', protocol: 1 });
  await reject(undefined, 401);
  await http('/v1/host/devices', 401);

  const registration = hostCode();
  await http('/v1/devices/register', 401, { method: 'POST', body: { code: registration, name: 'Android' } });
  const host = await http('/v1/hosts/register', 201, { method: 'POST', body: { code: registration } });
  await http('/v1/hosts/register', 401, { method: 'POST', body: { code: registration } });
  const otherHost = await http('/v1/hosts/register', 201, { method: 'POST', body: { code: hostCode() } });

  const issuePairCode = () => http('/v1/host/pair-code', 201, { method: 'POST', token: host.token });
  const enroll = (code, status) => http('/v1/devices/register', status, { method: 'POST', body: { code, name: 'Android' } });
  const replaced = await issuePairCode();
  const { code } = await issuePairCode();
  await enroll(replaced.code, 401);
  await http('/v1/hosts/register', 401, { method: 'POST', body: { code } });
  const device = await enroll(code, 201);
  await enroll(code, 401);
  await reject(device.token, 403);

  const action = `/v1/host/devices/${device.id}/approve`;
  await http(action, 401, { method: 'POST', token: device.token });
  await http(action, 404, { method: 'POST', token: otherHost.token });
  assert.equal((await http('/v1/device', 200, { token: device.token })).approved, false);
  await http(action, 200, { method: 'POST', token: host.token });
  assert.equal((await http('/v1/host/devices', 200, { token: host.token })).devices[0].approved, true);

  const phone = peer(device.token);
  assert.deepEqual(await phone.next(), { type: 'ready', role: 'device', id: device.id });
  assert.deepEqual(await phone.next(), { type: 'host', online: false });
  phone.ws.send(Buffer.from([1]));
  assert.deepEqual(await phone.next(), { type: 'unavailable' });

  const mac = peer(host.token);
  const foreign = peer(otherHost.token);
  assert.equal((await mac.next()).role, 'host');
  assert.equal((await foreign.next()).role, 'host');
  assert.deepEqual(await phone.next(), { type: 'host', online: true });
  assert.deepEqual(await mac.next(), { type: 'device', id: device.id, online: true });

  const payload = randomBytes(64);
  const routed = Buffer.concat([Buffer.from(device.id.replaceAll('-', ''), 'hex'), payload]);
  phone.ws.send(payload);
  assert.deepEqual(await mac.next(), routed);
  foreign.ws.send(routed);
  assert.deepEqual(await foreign.next(), { type: 'unavailable', id: device.id });
  mac.ws.send(routed);
  assert.deepEqual(await phone.next(), payload);

  const phoneClosed = once(phone.ws, 'close');
  await http(`/v1/host/devices/${device.id}`, 200, { method: 'DELETE', token: host.token });
  await phoneClosed;
  assert.deepEqual(await mac.next(), { type: 'device', id: device.id, online: false });
  await reject(device.token, 401);
  await http('/v1/device', 401, { token: device.token });

  const backup = join(root, 'backup.sqlite');
  execFileSync(process.execPath, ['admin.mjs', 'backup', backup], { env });
  const restored = new Store(backup);
  assert.equal(restored.authenticate(host.token).role, 'host');
  assert.equal(restored.authenticate(device.token), null);
  assert.equal(restored.db.prepare('SELECT token_hash FROM hosts WHERE id = ?').get(host.id).token_hash.length, 64);
  restored.db.close();
});

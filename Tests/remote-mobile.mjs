import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { setTimeout as delay } from 'node:timers/promises';
import { test } from 'node:test';
import { WebSocket } from '../Relay/node_modules/ws/wrapper.mjs';
import { Store } from '../Relay/store.mjs';
import crypto from '../Resources/Mobile/relay-crypto.js';

test('Mac and Android exchange encrypted actions through the relay', { timeout: 25_000 }, async (t) => {
    const root = mkdtempSync(join(tmpdir(), 'buro-remote-'));
    const database = join(root, 'relay.sqlite');
    const store = new Store(database);
    const { code } = store.issueCode();
    store.db.close();
    const relay = spawn(process.execPath, ['Relay/server.mjs'], {
        env: { ...process.env, BURO_RELAY_DB: database, BURO_RELAY_BIND: '127.0.0.1', PORT: '0' },
        stdio: ['ignore', 'pipe', 'inherit']
    });
    const children = [relay];
    const sockets = [];
    const service = 'buro-test-' + globalThis.crypto.randomUUID();
    t.after(() => {
        for (const socket of sockets) socket.terminate();
        for (const process of children) process.kill();
        spawnSync('/usr/bin/security', ['delete-generic-password', '-s', service + ':' + base], { stdio: 'ignore' });
        rmSync(root, { recursive: true, force: true });
    });
    const [relayLog] = await once(relay.stdout, 'data');
    const base = 'http://127.0.0.1:' + String(relayLog).match(/port (\d+)/)[1];
    const host = spawn(resolve(process.env.BURO_REMOTE_FIXTURE || 'Build/t-RemoteMobile'), [root, base, code, service],
        { stdio: ['pipe', 'pipe', 'inherit'] });
    children.push(host);
    const hostLines = createInterface({ input: host.stdout })[Symbol.asyncIterator]();
    const link = new URL((await hostLines.next()).value);
    assert.equal(link.protocol, 'buropair:');
    assert.equal(link.searchParams.get('relay'), base);
    const hostID = link.searchParams.get('host');
    const phone = await crypto.identity();
    const registration = await fetch(base + '/v1/devices/register', {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ code: link.searchParams.get('code'), name: 'Android · ' + phone.publicKey })
    });
    assert.equal(registration.status, 201);
    const device = await registration.json();
    assert.equal(device.approved, false);
    assert.equal(device.hostID, hostID);
    host.stdin.write('approve\n');
    assert.equal((await hostLines.next()).value, phone.fingerprint);
    assert.equal((await hostLines.next()).value, 'approved');
    const keys = await crypto.keys(phone.key, link.searchParams.get('key'), hostID, device.id);

    async function connect() {
        const socket = new WebSocket(base.replace('http', 'ws') + '/v1/connect', {
            headers: { Authorization: 'Bearer ' + device.token }
        });
        sockets.push(socket);
        const frames = [];
        socket.on('message', (payload, binary) => { if (binary) frames.push(payload); });
        await once(socket, 'open');
        async function next() {
            for (let i = 0; i < 300 && !frames.length; i++) await delay(10);
            assert.ok(frames.length, 'Mac did not answer');
            return crypto.open(frames.shift().toString('base64'), keys.response);
        }
        async function send(frame) {
            const payload = Buffer.from(await crypto.seal(frame, keys.request), 'base64');
            socket.send(payload);
            return payload;
        }
        const hello = globalThis.crypto.randomUUID();
        await send({ type: 'hello', id: hello });
        const ready = await next();
        assert.equal(ready.type, 'ready');
        assert.equal(ready.id.toLowerCase(), hello);
        let index = 0;
        function request(path, body) {
            return {
                type: 'request', id: globalThis.crypto.randomUUID(), session: ready.session, index: ++index,
                path: '/api' + path, method: body ? 'POST' : 'GET', body: body && crypto.encodeBody(body)
            };
        }
        async function response(frame) {
            const answer = await next();
            assert.equal(answer.id.toLowerCase(), frame.id);
            assert.equal(answer.status, 200);
            return crypto.decodeBody(answer.body);
        }
        return { socket, send, request, response, next, frames, async api(path, body) {
            const frame = request(path, body);
            await send(frame);
            return response(frame);
        } };
    }

    let client = await connect();
    const board = await client.api('/board');
    assert.equal(board.cards[0].title, 'Карточка для Android');
    const card = '/cards/' + board.cards[0].id;
    const original = { text: 'Вызвать подтверждение', requestID: globalThis.crypto.randomUUID() };
    const launch = client.request(card + '/message', original);
    const encrypted = await client.send(launch);
    assert.ok(!encrypted.includes(Buffer.from(original.text)));
    assert.equal((await client.response(launch)).queued, false);
    client.socket.send(encrypted);
    await delay(120);
    assert.equal(client.frames.length, 0, 'replayed frame was processed');

    const pending = await client.api(card);
    assert.equal(pending.approvals.length, 1);
    const followUp = { text: 'Уточнение с телефона', requestID: globalThis.crypto.randomUUID() };
    assert.equal((await client.api(card + '/message', followUp)).queued, true);
    assert.equal((await client.api(card + '/message', followUp)).queued, true);
    await client.api(card + '/approval', { token: pending.approvals[0].token, allow: true });

    client.socket.close();
    host.stdin.write('restart\n');
    assert.equal((await hostLines.next()).value, 'restarted');
    client = await connect();
    client.socket.send(encrypted);
    await delay(120);
    assert.equal(client.frames.length, 0, 'old session remained valid after restart');
    const repeated = await client.api(card + '/message', original);
    assert.equal(repeated.queued, false);
    assert.equal(repeated.card.draft, 'Незавершённый черновик на Mac');
    assert.equal(repeated.card.messages.filter((message) => message.kind === 'user').length, 2);
    assert.equal(repeated.card.messages.filter((message) => message.kind === 'agent').length, 2);

    const disconnected = once(client.socket, 'close');
    host.stdin.write('revoke\n');
    assert.equal((await hostLines.next()).value, 'revoked');
    await disconnected;
    const status = await fetch(base + '/v1/device', { headers: { Authorization: 'Bearer ' + device.token } });
    assert.equal(status.status, 401);
    host.stdin.end('quit\n');
    assert.equal((await once(host, 'exit'))[0], 0);
});

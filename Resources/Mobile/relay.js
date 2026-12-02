'use strict';

if (location.origin === 'https://appassets.androidplatform.net') {
    window.BuroRemote = (() => {
        const node = (id) => document.getElementById(id);
        const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i;
        const token = /^[a-zA-Z0-9_-]{43}$/;
        const ms = 12000;
        const pending = new Map();
        let port, registration, keys, generation, session, hello, retry, handshake, socketWait;
        let index = 0;
        let registering = false;
        let statusCheck = false;
        let approved = false;
        let outbox = Promise.resolve();

        function store(mode, action) {
            return new Promise((resolve, reject) => {
                const opening = indexedDB.open('buro-android', 1);
                opening.onupgradeneeded = () => opening.result.createObjectStore('device');
                opening.onerror = () => reject(opening.error);
                opening.onsuccess = () => {
                    const db = opening.result;
                    const transaction = db.transaction('device', mode);
                    const result = action(transaction.objectStore('device'));
                    transaction.oncomplete = () => { db.close(); resolve(result.result); };
                    transaction.onabort = () => { db.close(); reject(transaction.error); };
                };
            });
        }

        function display(message, online = false) {
            node('pairing-issue').hidden = !message;
            node('pairing-issue').textContent = message || '';
            window.dispatchEvent(new CustomEvent('buro-remote-status', { detail: { approved, online, message } }));
        }

        function wait(id) {
            return new Promise((resolve, reject) => {
                const timer = setTimeout(() => {
                    pending.delete(id);
                    reject(new Error('The Mac did not respond. Retry when the connection is restored.'));
                }, ms);
                pending.set(id, { resolve, reject, timer });
            });
        }

        function settle(id, value, error) {
            const request = pending.get(id);
            if (!request) return;
            clearTimeout(request.timer);
            pending.delete(id);
            if (error) request.reject(error);
            else request.resolve(value);
        }

        function send(message) { port.postMessage(JSON.stringify({ relay: registration?.relay, ...message })); }

        function http(kind, values) {
            const id = crypto.randomUUID();
            const answer = wait(id);
            send({ id, kind, ...values });
            return answer;
        }

        function clearConnection() {
            clearTimeout(retry);
            clearTimeout(handshake);
            clearTimeout(socketWait);
            generation = null;
            session = null;
            hello = null;
            index = 0;
            if (port) send({ kind: 'close' });
        }

        function offline(message, delay = 3000) {
            clearConnection();
            display(message);
            if (registration) retry = setTimeout(checkDevice, delay);
        }

        async function forget(message) {
            clearConnection();
            registration = null;
            keys = null;
            approved = false;
            node('remote-fingerprint').hidden = true;
            node('remote-reset').hidden = true;
            node('pairing-input').value = '';
            display(message);
            await store('readwrite', (db) => db.delete('registration'));
        }

        async function checkDevice() {
            if (!registration || statusCheck) return;
            statusCheck = true;
            const current = registration;
            try {
                const response = await http('status', { token: current.token });
                if (registration !== current) return;
                if (response.status === 401) {
                    await forget('Access revoked. Get a new QR code from your Mac.');
                    return;
                }
                if (response.status !== 200) throw new Error('Relay offline.');
                if (response.body?.id?.toLowerCase() !== current.id || response.body?.hostID?.toLowerCase() !== current.host) {
                    throw new Error('The relay returned a different device.');
                }
                if (!response.body.approved) {
                    offline('Compare the fingerprints and approve the phone on your Mac.', 2000);
                    return;
                }
                approved = true;
                display('Connecting to Mac…');
                keys ||= await RelayCrypto.keys(current.key, current.hostKey, current.host, current.id);
                if (registration !== current) return;
                generation = crypto.randomUUID();
                send({ kind: 'connect', token: current.token, id: generation });
                socketWait = setTimeout(() => offline('Relay offline.'), ms);
            } catch (error) {
                if (registration === current) offline(error.message);
            } finally {
                statusCheck = false;
            }
        }

        function showFingerprint() {
            node('remote-fingerprint').textContent = 'Phone fingerprint: ' + registration.fingerprint;
            node('remote-fingerprint').hidden = false;
            node('remote-reset').hidden = false;
        }

        async function pair(value) {
            if (!port || registering || registration) return;
            registering = true;
            try {
                const url = new URL(value.trim());
                const code = url.searchParams.get('code') || '';
                const host = (url.searchParams.get('host') || '').toLowerCase();
                const hostKey = url.searchParams.get('key') || '';
                const endpoint = new URL(url.searchParams.get('relay'));
                if (endpoint.protocol !== 'https:' || endpoint.username || endpoint.password || endpoint.pathname !== '/' || endpoint.search || endpoint.hash) throw new Error('Invalid relay address.');
                const relay = endpoint.origin;
                if (url.protocol !== 'buropair:' || url.hostname !== 'connect' || !token.test(code) ||
                    !uuid.test(host) || !/^[a-zA-Z0-9_-]{87}$/.test(hostKey)) {
                    throw new Error('Open the Android pairing QR code on your Mac.');
                }
                const local = await RelayCrypto.identity();
                await RelayCrypto.keys(local.key, hostKey, host, host);
                const result = await http('register', { code, relay, name: 'Android · ' + local.publicKey });
                if (result.status === 401) throw new Error('The code expired or has already been used. Get a new code on your Mac.');
                if (result.status !== 201) throw new Error('Phone registration failed. Check the connection and QR code.');
                const id = result.body?.id?.toLowerCase() || '';
                if (!uuid.test(id) || result.body.hostID?.toLowerCase() !== host || !token.test(result.body.token || '')) {
                    throw new Error('The phone received an invalid registration.');
                }
                const next = { id, host, hostKey, relay, token: result.body.token, key: local.key, fingerprint: local.fingerprint };
                await store('readwrite', (db) => db.put(next, 'registration'));
                registration = next;
                node('pairing-input').value = '';
                showFingerprint();
                await checkDevice();
            } catch (error) {
                display(error instanceof TypeError ? 'Paste the pairing link from your Mac.' : error.message);
            } finally {
                registering = false;
            }
        }

        async function startHandshake() {
            if (hello || session) return;
            const current = generation;
            hello = crypto.randomUUID();
            const data = await RelayCrypto.seal({ type: 'hello', id: hello }, keys.request);
            if (generation !== current) return;
            send({ kind: 'send', id: current, data });
            handshake = setTimeout(() => offline('The Mac did not confirm the secure connection.'), ms);
        }

        async function receive(message) {
            if (message.kind === 'http') {
                settle(message.id, message);
                return;
            }
            if (message.kind === 'scan') {
                await pair(message.value);
                return;
            }
            if (message.id !== generation) return;
            if (message.kind === 'closed') {
                offline('Mac offline.');
                return;
            }
            if (message.kind === 'event') {
                const event = JSON.parse(message.data);
                if (event.type === 'ready') clearTimeout(socketWait);
                if (event.type === 'host' && event.online) await startHandshake();
                if ((event.type === 'host' && !event.online) || event.type === 'unavailable') {
                    session = null;
                    hello = null;
                    clearTimeout(handshake);
                    display('Open AI Command Center on your Mac to reconnect.');
                }
                return;
            }
            if (message.kind !== 'frame') return;
            const frame = await RelayCrypto.open(message.data, keys.response);
            if (message.id !== generation) return;
            if (frame.type === 'ready' && hello && uuid.test(frame.session) && frame.id.toLowerCase() === hello) {
                session = frame.session.toLowerCase();
                index = 0;
                hello = null;
                clearTimeout(handshake);
                display('', true);
            } else if (frame.type === 'response' && session && frame.session?.toLowerCase() === session) {
                settle(frame.id.toLowerCase(), { status: frame.status, payload: RelayCrypto.decodeBody(frame.body) });
            }
        }

        async function api(path, options) {
            if (!session) throw new Error('Mac offline.');
            const id = crypto.randomUUID();
            const current = generation;
            const frame = { type: 'request', id, session, index: ++index, path: '/api' + path,
                method: options.method || 'GET', body: options.body ? RelayCrypto.encodeBody(options.body) : undefined };
            const answer = wait(id);
            outbox = outbox.then(async () => {
                const data = await RelayCrypto.seal(frame, keys.request);
                if (current !== generation || frame.session !== session) throw new Error('Connection to the Mac was interrupted.');
                if (data.length > 2796204) throw new Error('The message is too large.');
                send({ kind: 'send', id: current, data });
            }).catch((error) => settle(id, null, error));
            const result = await answer;
            if (result.status < 200 || result.status >= 300) {
                const error = new Error(result.payload.error || 'Mac returned error ' + result.status);
                error.received = true;
                throw error;
            }
            return result.payload;
        }

        window.addEventListener('message', async (event) => {
            if (port || event.data !== 'buro-android' || !event.ports[0]) return;
            port = event.ports[0];
            port.onmessage = (incoming) => receive(JSON.parse(incoming.data)).catch(() => {});
            node('remote-scan').disabled = false;
            node('pairing-send').disabled = false;
            try {
                registration = await store('readonly', (db) => db.get('registration'));
                if (registration) {
                    showFingerprint();
                    await checkDevice();
                }
            } catch {
                display('Could not load the saved Android connection.');
            }
        });

        node('remote-scan').onclick = () => {
            if (!registration) send({ kind: 'scan' });
        };
        node('remote-reset').onclick = async () => {
            if (confirm('Remove this connection from your phone? You can also revoke access on your Mac.')) {
                try { await forget(''); }
                catch { display('Could not remove the saved connection.'); }
            }
        };
        node('pairing-send').onclick = () => pair(node('pairing-input').value);
        window.addEventListener('online', () => {
            if (registration && !generation) {
                clearTimeout(retry);
                checkDevice();
            }
        });
        return { api, online: () => Boolean(session) };
    })();
}

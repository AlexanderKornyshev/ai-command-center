import { createServer } from 'node:http';
import { umask } from 'node:process';
import { WebSocket, WebSocketServer } from 'ws';
import { isToken, Store } from './store.mjs';

const uuidPattern = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/;
const maxJSON = 4096;
const maxMessage = 2 * 1024 * 1024;
const routeBytes = 16;
const maxSockets = 128;

class HTTPError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
  }
}

function json(response, status, value) {
  response.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  });
  response.end(JSON.stringify(value));
}

function token(request) {
  return request.headers.authorization?.match(/^Bearer ([A-Za-z0-9_-]{43})$/i)?.[1];
}

async function jsonBody(request) {
  const contentType = request.headers['content-type']?.split(';')[0].trim().toLowerCase();
  if (contentType !== 'application/json') throw new HTTPError(415, 'expected_json');
  if (Number(request.headers['content-length']) > maxJSON) throw new HTTPError(413, 'body_too_large');

  const chunks = [];
  let size = 0;
  for await (const chunk of request.iterator({ destroyOnReturn: false })) {
    size += chunk.length;
    if (size > maxJSON) throw new HTTPError(413, 'body_too_large');
    chunks.push(chunk);
  }
  try {
    const value = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (value && typeof value === 'object' && !Array.isArray(value)) return value;
  } catch {
    // Invalid JSON and non-object JSON have the same response.
  }
  throw new HTTPError(400, 'malformed_body');
}

function uuidBytes(id) {
  return Buffer.from(id.replaceAll('-', ''), 'hex');
}

function bytesUUID(bytes) {
  const hex = bytes.toString('hex');
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-');
}

umask(0o077);
const store = new Store(process.env.BURO_RELAY_DB ?? './relay.sqlite');
const sockets = new Map();
const webSockets = new WebSocketServer({
  noServer: true,
  perMessageDeflate: false,
  maxPayload: maxMessage + routeBytes,
});

function send(socket, data, binary = false) {
  if (socket?.readyState !== WebSocket.OPEN) return false;
  if (socket.bufferedAmount + Buffer.byteLength(data) > 2 * maxMessage) {
    socket.terminate();
    return false;
  }
  socket.send(data, { binary }, (error) => { if (error) socket.terminate(); });
  return true;
}

function event(socket, type, data = {}) {
  return send(socket, JSON.stringify({ type, ...data }));
}

function notify(principal, online) {
  if (principal.role === 'host') {
    for (const entry of sockets.values()) {
      if (entry.principal.role === 'device' && entry.principal.hostID === principal.id) {
        event(entry.socket, 'host', { online });
      }
    }
  } else {
    event(sockets.get(principal.hostID)?.socket, 'device', { id: principal.id, online });
  }
}

function detach(id, socket) {
  const entry = sockets.get(id);
  if (entry?.socket !== socket) return;
  sockets.delete(id);
  notify(entry.principal, false);
}

webSockets.on('connection', (socket, principal) => {
  const previous = sockets.get(principal.id)?.socket;
  sockets.set(principal.id, { principal, socket, alive: true });
  previous?.terminate();
  socket.on('close', () => detach(principal.id, socket));
  socket.on('error', () => socket.terminate());
  socket.on('pong', () => {
    const entry = sockets.get(principal.id);
    if (entry?.socket === socket) entry.alive = true;
  });

  event(socket, 'ready', { id: principal.id, role: principal.role });
  if (principal.role === 'host') {
    for (const entry of sockets.values()) {
      if (entry.principal.role === 'device' && entry.principal.hostID === principal.id) {
        event(socket, 'device', { id: entry.principal.id, online: true });
      }
    }
  } else {
    event(socket, 'host', { online: sockets.has(principal.hostID) });
  }
  notify(principal, true);

  socket.on('message', (data, binary) => {
    if (sockets.get(principal.id)?.socket !== socket) return;
    if (!binary) return socket.close(1003, 'binary frames required');

    if (principal.role === 'device') {
      if (data.length === 0 || data.length > maxMessage) return socket.close(1009, 'invalid message size');
      const host = sockets.get(principal.hostID)?.socket;
      if (!send(host, Buffer.concat([uuidBytes(principal.id), data]), true)) {
        event(socket, 'unavailable');
      }
    } else {
      if (data.length <= routeBytes) return socket.close(1008, 'missing route or payload');
      const id = bytesUUID(data.subarray(0, routeBytes));
      const peer = sockets.get(id);
      if (peer?.principal.role !== 'device' || peer.principal.hostID !== principal.id ||
          !send(peer.socket, data.subarray(routeBytes), true)) {
        event(socket, 'unavailable', { id });
      }
    }
  });
});

const heartbeat = setInterval(() => {
  for (const { socket, alive, principal } of sockets.values()) {
    if (!alive || socket.readyState !== WebSocket.OPEN) {
      detach(principal.id, socket);
      socket.terminate();
    } else {
      sockets.get(principal.id).alive = false;
      socket.ping();
    }
  }
}, 20_000).unref();

const server = createServer({ requestTimeout: 15_000, headersTimeout: 10_000, maxHeaderSize: 8192 }, async (request, response) => {
  const path = request.url;
  const method = request.method;

  try {
    if (path === '/healthz' && method === 'GET') {
      store.health();
      return json(response, 200, { status: 'ok', protocol: 1 });
    }
    if (path === '/v1/hosts/register' && method === 'POST') {
      const { code } = await jsonBody(request);
      const registered = isToken(code) && store.enroll(code);
      if (!registered) throw new HTTPError(401, 'invalid_code');
      return json(response, 201, { id: registered.id, token: registered.token });
    }
    if (path === '/v1/devices/register' && method === 'POST') {
      const body = await jsonBody(request);
      const name = typeof body.name === 'string' ? body.name.trim() : '';
      if (!name || name.length > 80 || /[\p{Cc}\p{Cf}]/u.test(name)) throw new HTTPError(400, 'invalid_device_name');
      const registered = isToken(body.code) && store.enroll(body.code, name);
      if (!registered) throw new HTTPError(401, 'invalid_code');
      if (registered.full) throw new HTTPError(409, 'device_limit');
      return json(response, 201, { ...registered, approved: false });
    }
    if (path === '/v1/device' && method === 'GET') {
      const principal = store.authenticate(token(request));
      if (principal?.role !== 'device') throw new HTTPError(401, 'unauthorized');
      return json(response, 200, { id: principal.id, hostID: principal.hostID, approved: principal.approved });
    }
    if (path?.startsWith('/v1/host/')) {
      const principal = store.authenticate(token(request));
      if (principal?.role !== 'host') throw new HTTPError(401, 'unauthorized');
      if (path === '/v1/host/pair-code' && method === 'POST') {
        return json(response, 201, store.issueCode(principal.id));
      }
      if (path === '/v1/host/devices' && method === 'GET') {
        const devices = store.devices(principal.id).map(({ id, name, createdAt, expiresAt }) => ({
          id, name, createdAt, expiresAt, approved: expiresAt === null,
        }));
        return json(response, 200, { devices });
      }
      const [, , , resource, id, action, extra] = path.split('/');
      if (resource === 'devices' && uuidPattern.test(id ?? '') && extra === undefined) {
        if (action === 'approve' && method === 'POST') {
          if (!store.approve(principal.id, id)) throw new HTTPError(404, 'device_not_found');
          return json(response, 200, { approved: true });
        }
        if (action === undefined && method === 'DELETE') {
          if (!store.revoke(principal.id, id)) throw new HTTPError(404, 'device_not_found');
          const socket = sockets.get(id)?.socket;
          if (socket) {
            detach(id, socket);
            socket.terminate();
          }
          return json(response, 200, { revoked: true });
        }
      }
    }
    throw new HTTPError(404, 'not_found');
  } catch (error) {
    if (error instanceof HTTPError) {
      if (!request.complete) response.setHeader('Connection', 'close');
      return json(response, error.status, { error: error.message });
    }
    console.error('Relay request failed', error.name, error.code ?? '');
    if (!response.headersSent) json(response, 503, { error: 'unavailable' });
  }
});

function denyUpgrade(socket, status) {
  socket.end(`HTTP/1.1 ${status}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
}

server.on('upgrade', (request, socket, head) => {
  socket.on('error', () => socket.destroy());
  if (request.url !== '/v1/connect') return denyUpgrade(socket, '404 Not Found');
  try {
    const principal = store.authenticate(token(request));
    if (!principal) return denyUpgrade(socket, '401 Unauthorized');
    if (principal.role === 'device' && !principal.approved) return denyUpgrade(socket, '403 Forbidden');
    if (sockets.size >= maxSockets && !sockets.has(principal.id)) return denyUpgrade(socket, '503 Service Unavailable');
    webSockets.handleUpgrade(request, socket, head, (connection) => {
      webSockets.emit('connection', connection, principal);
    });
  } catch (error) {
    console.error('Relay upgrade failed', error.name, error.code ?? '');
    socket.destroy();
  }
});

server.listen(Number(process.env.PORT ?? 8080), process.env.BURO_RELAY_BIND ?? '0.0.0.0', () => {
  console.log(`Buro relay protocol 1 listening on port ${server.address().port}`);
});

function stop() {
  clearInterval(heartbeat);
  server.close();
  for (const connection of webSockets.clients) connection.terminate();
  webSockets.close(() => store.db.close());
}

process.once('SIGTERM', stop);
process.once('SIGINT', stop);

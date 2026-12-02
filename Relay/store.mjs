import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';

const bootstrapLifetime = 10 * 60_000;
const pairLifetime = 5 * 60_000;
const approvalLifetime = 15 * 60_000;
const deviceLimit = 16;
const tokenPattern = /^[A-Za-z0-9_-]{43}$/;

function hash(value) {
  return createHash('sha256').update(value).digest('hex');
}

function credential() {
  return randomBytes(32).toString('base64url');
}

export function isToken(value) {
  return typeof value === 'string' && tokenPattern.test(value);
}

export class Store {
  constructor(path) {
    this.db = new DatabaseSync(path);
    this.db.exec(`
      PRAGMA busy_timeout = 5000;
      PRAGMA journal_mode = WAL;
      PRAGMA foreign_keys = ON;
      CREATE TABLE IF NOT EXISTS hosts (
        id TEXT PRIMARY KEY, token_hash TEXT UNIQUE NOT NULL
      ) STRICT;
      CREATE TABLE IF NOT EXISTS codes (
        token_hash TEXT PRIMARY KEY, host_id TEXT REFERENCES hosts(id) ON DELETE CASCADE,
        expires_at INTEGER NOT NULL
      ) STRICT;
      CREATE UNIQUE INDEX IF NOT EXISTS codes_per_host ON codes(COALESCE(host_id, ''));
      CREATE TABLE IF NOT EXISTS devices (
        id TEXT PRIMARY KEY, host_id TEXT NOT NULL REFERENCES hosts(id) ON DELETE CASCADE,
        token_hash TEXT UNIQUE NOT NULL, name TEXT NOT NULL, created_at INTEGER NOT NULL,
        expires_at INTEGER
      ) STRICT;
      CREATE INDEX IF NOT EXISTS devices_by_host ON devices(host_id);
    `);
  }

  health() {
    this.db.prepare('SELECT 1 FROM hosts LIMIT 1').get();
  }

  backup(destination) {
    this.db.prepare('VACUUM INTO ?').run(destination);
  }

  issueCode(hostID = null) {
    const code = credential();
    const now = Date.now();
    const expiresAt = now + (hostID ? pairLifetime : bootstrapLifetime);
    this.db.prepare('DELETE FROM codes WHERE expires_at <= ?').run(now);
    this.db.prepare(`
      INSERT INTO codes VALUES (?, ?, ?) ON CONFLICT(COALESCE(host_id, ''))
      DO UPDATE SET token_hash = excluded.token_hash, expires_at = excluded.expires_at
    `).run(hash(code), hostID, expiresAt);
    return { code, expiresAt };
  }

  enroll(code, name = null) {
    const token = credential();
    const id = randomUUID();
    const now = Date.now();
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const grant = this.db.prepare(`
        SELECT host_id FROM codes
        WHERE token_hash = ? AND expires_at > ? AND (host_id IS NULL) = ?
      `).get(hash(code), now, name === null ? 1 : 0);
      if (!grant) return null;

      if (name === null) {
        this.db.prepare('INSERT INTO hosts VALUES (?, ?)').run(id, hash(token));
      } else {
        this.db.prepare('DELETE FROM devices WHERE expires_at <= ?').run(now);
        const { count } = this.db.prepare('SELECT count(*) AS count FROM devices WHERE host_id = ?').get(grant.host_id);
        if (count >= deviceLimit) return { full: true };
        this.db.prepare('INSERT INTO devices VALUES (?, ?, ?, ?, ?, ?)')
          .run(id, grant.host_id, hash(token), name, now, now + approvalLifetime);
      }
      this.db.prepare('DELETE FROM codes WHERE token_hash = ?').run(hash(code));
      this.db.exec('COMMIT');
      return { id, token, hostID: grant.host_id };
    } finally {
      if (this.db.isTransaction) this.db.exec('ROLLBACK');
    }
  }

  authenticate(token) {
    if (!isToken(token)) return null;
    const digest = hash(token);
    const host = this.db.prepare('SELECT id FROM hosts WHERE token_hash = ?').get(digest);
    if (host) return { role: 'host', id: host.id, hostID: host.id };
    const device = this.db.prepare(`
      SELECT id, host_id, expires_at FROM devices WHERE token_hash = ?
      AND (expires_at IS NULL OR expires_at > ?)
    `).get(digest, Date.now());
    if (!device) return null;
    return { role: 'device', id: device.id, hostID: device.host_id, approved: device.expires_at === null };
  }

  devices(hostID) {
    return this.db.prepare(`
      SELECT id, name, created_at AS createdAt, expires_at AS expiresAt FROM devices
      WHERE host_id = ? AND (expires_at IS NULL OR expires_at > ?) ORDER BY created_at
    `).all(hostID, Date.now());
  }

  approve(hostID, id) {
    return this.db.prepare(`
      UPDATE devices SET expires_at = NULL
      WHERE host_id = ? AND id = ? AND (expires_at IS NULL OR expires_at > ?)
    `).run(hostID, id, Date.now()).changes === 1;
  }

  revoke(hostID, id) {
    return this.db.prepare('DELETE FROM devices WHERE host_id = ? AND id = ?').run(hostID, id).changes === 1;
  }
}

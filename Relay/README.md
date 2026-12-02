# Self-hosted relay

The relay pairs a Mac with Android clients. It stores device registrations and token hashes in SQLite. The clients encrypt the contents of task messages end to end.

## Start the server

Use a host with Docker Engine and Compose, a DNS record pointing at the host and TCP ports 80 and 443 open. From the Relay directory, set BURO_RELAY_DOMAIN in a local .env file to your DNS name. Start Caddy and the relay, then verify the HTTPS endpoint.

```sh
docker compose -f compose.yaml -f compose.caddy.yaml up -d --build --wait
curl -fsS https://relay.example.com/healthz
docker compose exec relay node admin.mjs issue-host-code
```

A healthy service returns `{"status":"ok","protocol":1}`. The registration code expires after ten minutes. In Mobile access on the Mac, save your HTTPS origin, then enter the code. Request Android pairing, scan the QR code in the Android app and compare the fingerprints before approving the phone. The QR code supplies the relay origin to Android. The Mac must remain awake. With an existing reverse proxy, use compose.proxy.yaml in place of compose.caddy.yaml. Forward HTTPS and WebSocket traffic to the loopback port 18080. A Traefik example is included.

## Backups

Keep a restricted backup of the SQLite registrations before updating.

```sh
install -d -m 0700 backups
stamp=$(date -u +%Y%m%dT%H%M%SZ)
docker compose exec -T relay node admin.mjs backup "/data/backup-${stamp}.sqlite"
docker compose cp "relay:/data/backup-${stamp}.sqlite" "backups/relay-${stamp}.sqlite"
docker compose exec -T relay rm "/data/backup-${stamp}.sqlite"
```

To restore, stop the relay, restore the snapshot as /data/relay.sqlite on the data volume, remove any old -wal and -shm companions, and grant the container user (UID 1000) read and write access before restarting.

## Development

Use Node.js 24 or later. Run `npm ci` and `npm test` in this directory. The test starts its own loopback server and uses temporary registration data.

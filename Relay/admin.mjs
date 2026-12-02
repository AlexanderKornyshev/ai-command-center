import { umask } from 'node:process';
import { Store } from './store.mjs';

umask(0o077);
const [, , command, destination] = process.argv;
const path = process.env.BURO_RELAY_DB ?? './relay.sqlite';

if (command === 'issue-host-code' && !destination) {
  const store = new Store(path);
  const { code, expiresAt } = store.issueCode();
  console.log(JSON.stringify({ code, expiresAt: new Date(expiresAt).toISOString() }));
} else if (command === 'backup' && destination && destination !== path) {
  const store = new Store(path);
  store.backup(destination);
  console.log(destination);
} else {
  console.error('Usage: node admin.mjs issue-host-code | backup <new-sqlite-path>');
  process.exitCode = 2;
}

// Limites du compte Codex sans consommer de tokens : `codex app-server`, méthode account/rateLimits/read.
// Usage : node lib/codex-limits.mjs — affiche le marqueur d'utilisation.
import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { fromCodexRateLimits, marker } from './usage.mjs';

const TIMEOUT_MS = 30_000;
const child = spawn('codex', ['app-server'], { stdio: ['pipe', 'pipe', 'inherit'] });
const send = (message) => child.stdin.write(JSON.stringify(message) + '\n');

const finish = (code, text) => {
  (code ? console.error : console.log)(text);
  child.kill();
  process.exit(code);
};
setTimeout(() => finish(1, 'Codex ne répond pas.'), TIMEOUT_MS);
child.on('error', (e) => finish(1, `Codex introuvable : ${e.message}`));
child.on('exit', () => finish(1, 'Codex s\'est arrêté avant de répondre.'));

createInterface({ input: child.stdout }).on('line', (line) => {
  let message;
  try { message = JSON.parse(line); } catch { return; }
  if (message.id === 1) {
    if (message.error) finish(1, `Codex : ${message.error.message}`);
    send({ method: 'initialized' });
    send({ id: 2, method: 'account/rateLimits/read' });
  } else if (message.id === 2) {
    if (message.error) finish(1, `Codex : ${message.error.message}`);
    finish(0, marker(fromCodexRateLimits(message.result.rateLimits)));
  }
});

send({ id: 1, method: 'initialize', params: { clientInfo: { name: 'atelier', title: 'Atelier', version: '1.0' } } });

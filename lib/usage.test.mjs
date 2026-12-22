import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { fromClaudeStream, fromCodexRollout, fromCodexRateLimits, fromAgyOutput, marker, nettoyer } from './usage.mjs';

const NOW = '2026-12-21T22:33:11.000Z';
const lines = (...objs) => objs.map((o) => JSON.stringify(o)).join('\n');

test('Claude : fenêtres réelles, tokens et résumé tirés du flux', () => {
  const stream = lines(
    { type: 'system' },
    { type: 'rate_limit_event', rate_limit_info: { unifiedWindows: { five_hour: { utilization: 0.4, resetsAt: 1 } } } },
    { type: 'rate_limit_event', rate_limit_info: { unifiedWindows: { five_hour: { utilization: 0.62, resetsAt: 1797900000 }, seven_day: { utilization: 0.08, resetsAt: 1797998400 } } } },
    { type: 'result', result: 'Fait.', usage: { input_tokens: 2, cache_creation_input_tokens: 100, cache_read_input_tokens: 50, output_tokens: 8 } },
  );
  const { usage, summary } = fromClaudeStream(stream, NOW);
  assert.equal(summary, 'Fait.');
  assert.deepEqual(usage, {
    moteur: 'claude', releve: NOW, tokens: 160,
    fenetres: [{ minutes: 300, utilise: 62, reset: 1797900000 }, { minutes: 10080, utilise: 8, reset: 1797998400 }],
  });
});

test('Claude : flux coupé ou sans pourcentage → aucune fenêtre inventée', () => {
  const { usage, summary } = fromClaudeStream('{"type":"system"}\n{"type":"rate_limit_event","rate_limit_info":{"status":"allowed"}}\n{"type":"res', NOW);
  assert.deepEqual(usage, { moteur: 'claude', releve: NOW, fenetres: [] });
  assert.equal(summary, '');
});

test('Codex : dernier relevé du journal de session', () => {
  const event = (used, total) => ({ type: 'event_msg', payload: { type: 'token_count', info: { total_token_usage: { total_tokens: total } },
    rate_limits: { primary: { used_percent: used, window_minutes: 300, resets_at: 5 }, secondary: null } } });
  assert.deepEqual(fromCodexRollout(lines(event(10, 100), { type: 'x' }, event(12.4, 900)), NOW), {
    moteur: 'codex', releve: NOW, tokens: 900, fenetres: [{ minutes: 300, utilise: 12, reset: 5 }],
  });
});

test('Codex : réponse de account/rateLimits/read', () => {
  const rateLimits = { primary: { usedPercent: 30, windowDurationMins: 300, resetsAt: 5 }, secondary: { usedPercent: 101, windowDurationMins: 10080, resetsAt: null } };
  assert.deepEqual(fromCodexRateLimits(rateLimits, NOW).fenetres, [{ minutes: 300, utilise: 30, reset: 5 }, { minutes: 10080, utilise: 100, reset: null }]);
});

test('Antigravity : seul un quota atteint est connu', () => {
  assert.deepEqual(fromAgyOutput('HTTP 429: RESOURCE_EXHAUSTED', 1, NOW), { moteur: 'agy', releve: NOW, fenetres: [], epuise: true });
  assert.deepEqual(fromAgyOutput('la page 429 est corrigée', 0, NOW), { moteur: 'agy', releve: NOW, fenetres: [] });
});

test('le marqueur reste un seul commentaire HTML', () => {
  const m = marker({ moteur: 'claude', note: '--> x' });
  assert.match(m, /^<!-- atelier-usage \{.*\} -->$/);
  assert.equal(m.indexOf('-->'), m.length - 3);
});

test('un relevé venu du moteur est réduit aux champs attendus', () => {
  const complet = { moteur: 'claude', releve: NOW, tokens: 160, fenetres: [{ minutes: 300, utilise: 62, reset: 5 }, { minutes: 10080, utilise: 8, reset: null }] };
  assert.deepEqual(nettoyer(complet), complet);
  assert.deepEqual(nettoyer({ moteur: 'agy', releve: NOW, fenetres: [], epuise: true }), { moteur: 'agy', releve: NOW, fenetres: [], epuise: true });
  assert.deepEqual(
    nettoyer({ moteur: 'claude', releve: 'hier', tokens: 'x', note: 'y'.repeat(9), epuise: 'oui', fenetres: [{ minutes: 'a' }, null, { minutes: 300, utilise: 900, reset: {} }] }),
    { moteur: 'claude', fenetres: [{ minutes: 300, utilise: 100, reset: null }] },
  );
  for (const faux of [null, [], 'x', { moteur: 'autre' }]) assert.equal(nettoyer(faux), null);
});

test('CLI marker : un fichier illisible n\'empêche pas de lire les autres', () => {
  const dir = mkdtempSync(join(tmpdir(), 'usage-'));
  writeFileSync(join(dir, 'a.json'), 'pas du json'); writeFileSync(join(dir, 'b.json'), '{"moteur":"agy"}');
  const sortie = execFileSync(process.execPath, [fileURLToPath(new URL('./usage.mjs', import.meta.url)), 'marker', join(dir, 'a.json'), join(dir, 'b.json')], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
  assert.equal(sortie, '<!-- atelier-usage {"moteur":"agy"} -->\n');
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { fromClaudeStream, marker, nettoyer } from './etapes.mjs';

const lines = (...objs) => objs.map((o) => JSON.stringify(o)).join('\n');
const dit = (text) => ({ type: 'assistant', message: { content: [{ type: 'text', text }] } });
const outil = (name, input, extra = {}) => ({ type: 'assistant', message: { content: [{ type: 'tool_use', name, input }] }, ...extra });
const init = { type: 'system', subtype: 'init', cwd: '/home/runner/work/site/site' };

test('Claude : chaque action du flux devient une étape lisible', () => {
  const flux = lines(
    init,
    dit('Je lis d\'abord les conventions.'),
    outil('Read', { file_path: '/home/runner/work/site/site/AGENTS.md' }),
    outil('Grep', { pattern: 'description' }),
    outil('Edit', { file_path: '/home/runner/work/site/site/index.html', old_string: 'a', new_string: 'b' }),
    outil('Write', { file_path: 'css/site.css', content: 'x' }),
    outil('Bash', { command: 'npm test', description: 'Lance les tests' }),
    outil('Bash', { command: 'git status\ngit diff' }),
    dit('Fait.'),
    { type: 'result', result: 'Fait.', duration_ms: 21400 },
  );
  assert.deepEqual(fromClaudeStream(flux), {
    moteur: 'claude',
    duree: 21,
    etapes: [
      { type: 'note', texte: 'Je lis d\'abord les conventions.' },
      { type: 'lu', texte: 'AGENTS.md' },
      { type: 'recherche', texte: 'description' },
      { type: 'modifie', texte: 'index.html' },
      { type: 'cree', texte: 'css/site.css' },
      { type: 'commande', texte: 'Lance les tests' },
      { type: 'commande', texte: 'git status' },
    ],
  });
});

test('Claude : répétitions regroupées, outils internes et flux coupé ignorés', () => {
  const flux = `${lines(
    init,
    outil('TodoWrite', { todos: [] }),
    outil('Edit', { file_path: 'a.css' }),
    outil('Edit', { file_path: 'a.css' }),
    outil('Read', {}),
    { type: 'user', message: { content: 'x' } },
  )}\n{"type":"assis`;
  assert.deepEqual(fromClaudeStream(flux), { moteur: 'claude', etapes: [{ type: 'modifie', texte: 'a.css' }] });
});

test('une clé ne passe jamais dans les étapes, publiques sur un dépôt public', () => {
  const cles = ['sk-ant-oat01-abcdefghijklmnop', 'ghp_abcdefghijklmnopqrstuvwxyz0123456789', 'github_pat_11ABCDEFG0abcdefghij_xyz', 'AIzaSyA1234567890abcdefghijklmnopqrstuv'];
  const propre = nettoyer({ moteur: 'claude', etapes: cles.map((c) => ({ type: 'commande', texte: `echo ${c}` })) });
  for (const { texte } of propre.etapes) assert.equal(texte, 'echo •••');
});

test('étapes venues du moteur : seuls les champs attendus passent, en nombre et taille limités', () => {
  const etapes = [{ type: 'pirate', texte: 'x' }, { type: 'lu', texte: 3 }, null, { type: 'lu', texte: 'a\u0000\nb', autre: 1 }, { type: 'note', texte: 'é'.repeat(900) }];
  const propre = nettoyer({ moteur: 'claude', duree: 'x', pirate: 1, etapes });
  assert.deepEqual(Object.keys(propre), ['moteur', 'etapes']);
  assert.deepEqual(propre.etapes[0], { type: 'lu', texte: 'a b' });
  assert.equal(propre.etapes[1].texte.length, 300);
  assert.equal(propre.etapes.length, 2);

  const long = nettoyer({ moteur: 'claude', etapes: Array.from({ length: 100 }, (_, i) => ({ type: 'lu', texte: `f${i}` })) });
  assert.equal(long.etapes.length, 60);
  assert.equal(long.omises, 40);
  assert.equal(long.etapes.at(-1).texte, 'f99', 'la fin du travail est gardée');
  assert.equal(nettoyer({ moteur: 'gpt', etapes: [] }), null);
  assert.equal(nettoyer({ moteur: 'claude', etapes: [] }), null, 'rien à montrer');
  assert.equal(nettoyer(null), null);
});

test('le marqueur reste un seul commentaire HTML', () => {
  const m = marker({ moteur: 'claude', etapes: [{ type: 'note', texte: '--> <!-- atelier-usage {} -->' }] });
  assert.match(m, /^<!-- atelier-etapes \{.*\} -->$/);
  assert.equal(m.indexOf('-->'), m.length - 3);
});

test('CLI : du flux au marqueur, sans rien écrire quand il n\'y a pas d\'étape', () => {
  const dir = mkdtempSync(join(tmpdir(), 'etapes-'));
  const cli = (...args) => execFileSync('node', [fileURLToPath(new URL('./etapes.mjs', import.meta.url)), ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
  const [flux, sortie] = [join(dir, 'flux.jsonl'), join(dir, 'etapes.json')];
  writeFileSync(flux, lines(init, outil('Read', { file_path: 'a.txt' })));
  cli('claude', flux, sortie);
  assert.deepEqual(JSON.parse(readFileSync(sortie, 'utf8')).etapes, [{ type: 'lu', texte: 'a.txt' }]);
  assert.equal(cli('marker', sortie), '<!-- atelier-etapes {"moteur":"claude","etapes":[{"type":"lu","texte":"a.txt"}]} -->\n');
  writeFileSync(sortie, 'pas du json');
  assert.equal(cli('marker', sortie), '');
  assert.equal(cli('marker', join(dir, 'absent.json')), '');
});

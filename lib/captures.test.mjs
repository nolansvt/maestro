import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { captureKind, webPlan, serve } from './captures.mjs';

const projet = (files) => {
  const dir = mkdtempSync(join(tmpdir(), 'captures-'));
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(dirname(join(dir, path)), { recursive: true });
    writeFileSync(join(dir, path), text);
  }
  return dir;
};
const actives = { captures: { web: true, natif: true } };

test('type de capture selon les fichiers et les réglages', () => {
  assert.equal(captureKind(['index.html'], actives), 'web');
  assert.equal(captureKind(['package.json', 'index.html', 'src/main.tsx'], actives), 'web');
  assert.equal(captureKind(['App.xcodeproj/project.pbxproj', 'docs/index.html'], actives), 'natif');
  assert.equal(captureKind(['ios/project.yml', 'ios/App/A.swift'], actives), 'natif');
  assert.equal(captureKind(['main.py'], actives), '');
  assert.equal(captureKind(['App.xcodeproj/project.pbxproj'], { captures: { web: true, natif: false } }), '');
  assert.equal(captureKind(['index.html'], { captures: { web: false } }), '');
  assert.equal(captureKind(['index.html'], {}), 'web');
});

test('un paquet Node sans site web n\'est pas photographié', () => {
  const vite = { scripts: { build: 'vite build' }, devDependencies: { vite: '6' } };
  assert.equal(captureKind(['package.json', 'src/a.ts'], actives, vite), 'web');
  assert.equal(captureKind(['package.json', 'src/cli.ts'], actives, { scripts: { build: 'tsc' }, devDependencies: { typescript: '5' } }), '');
  assert.equal(captureKind(['package.json', 'server.js'], actives, { dependencies: { express: '5' } }), '');
});

test('projet à compiler : installation selon le fichier de verrouillage', () => {
  assert.deepEqual(webPlan(projet({ 'package.json': '{"scripts":{"build":"vite build"}}', 'package-lock.json': '{}' })), { install: 'npm ci', build: 'npm run build' });
  assert.deepEqual(webPlan(projet({ 'package.json': '{"scripts":{"build":"x"}}', 'pnpm-lock.yaml': '' })), { install: 'npx --yes pnpm install --frozen-lockfile', build: 'npx --yes pnpm run build' });
  assert.deepEqual(webPlan(projet({ 'index.html': '' })), {});
});

test('le serveur sert les fichiers, replie sur index.html et reste dans son dossier', async () => {
  const dir = projet({ 'site/index.html': 'accueil', 'site/a.css': 'p{}', 'secret.txt': 'non' });
  const server = await serve(join(dir, 'site'));
  const get = async (p) => { const r = await fetch(server.url + p); return [r.status, r.headers.get('content-type'), await r.text()]; };
  try {
    assert.deepEqual(await get('/a.css'), [200, 'text/css', 'p{}']);
    assert.deepEqual(await get('/une/route'), [200, 'text/html; charset=utf-8', 'accueil']);
    assert.equal((await get('/absent.js'))[0], 404);
    assert.notEqual((await get('/%2e%2e/secret.txt'))[2], 'non');
  } finally { server.close(); }
});

test('CLI kind : lit le package.json indiqué, et tolère un contenu inattendu', () => {
  const dir = mkdtempSync(join(tmpdir(), 'kind-'));
  writeFileSync(join(dir, 'config.json'), '{}');
  const kind = (pkg) => {
    writeFileSync(join(dir, 'pkg.json'), pkg);
    return execFileSync(process.execPath, [fileURLToPath(new URL('./captures.mjs', import.meta.url)), 'kind', join(dir, 'config.json'), join(dir, 'pkg.json')], { input: 'package.json\n', encoding: 'utf8' }).trim();
  };
  assert.equal(kind('{"scripts":{"build":"vite build"},"devDependencies":{"vite":"1"}}'), 'web');
  for (const pkg of ['null', '', 'x']) assert.equal(kind(pkg), '');
});

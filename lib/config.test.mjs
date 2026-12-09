import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { mergeConfig, parseOverride } from './config.mjs';

test('surcharge partielle', () => assert.equal(mergeConfig({ claude: { modele: 'sonnet', etapesMax: 15 } }, { claude: { etapesMax: 5 } }).claude.modele, 'sonnet'));
test('tableau remplacé', () => assert.deepEqual(mergeConfig({ tri: { motsGros: ['a', 'b'] } }, { tri: { motsGros: ['c'] } }).tri.motsGros, ['c']));
test('sans surcharge', () => assert.deepEqual(mergeConfig({ a: 1 }, null), { a: 1 }));
test('défauts non mutés', () => { const d = { x: { y: 1 } }; mergeConfig(d, { x: { y: 2 } }); assert.equal(d.x.y, 1); });
test('JSON invalide → avertissement', () => { const r = parseOverride('{oops'); assert.equal(r.override, null); assert.match(r.warning, /\.atelier\.json illisible/); });
test('fichier absent', () => assert.deepEqual(parseOverride(null), { override: null, warning: null }));
test('atelier.config.json valide', () => assert.equal(JSON.parse(readFileSync('atelier.config.json', 'utf8')).tri.seuil, 3));

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { route } from './route.mjs';

const C = JSON.parse(readFileSync('atelier.config.json', 'utf8'));

test('typo → agy', () => assert.equal(route({ text: 'Corrige la typo du titre', labels: [], config: C }).engine, 'agy'));
test('refonte auth → claude', () => assert.equal(route({ text: "Refonte de l'authentification", labels: [], config: C }).engine, 'claude'));
test('design gros → agy', () => assert.equal(route({ text: 'Refonte complète du design, migration des styles', labels: [], config: C }).engine, 'agy'));
test('création image → agy', () => assert.equal(route({ text: 'Crée un logo et une illustration pour la page', labels: [], config: C }).engine, 'agy'));
test('design désactivé', () => assert.equal(route({ text: 'refonte migration couleur', labels: [], config: { ...C, tri: { ...C.tri, designVersAntigravity: false } } }).engine, 'claude'));
test('label claude gagne', () => assert.equal(route({ text: 'change la couleur', labels: ['claude'], config: C }).engine, 'claude'));
test('#agy gagne', () => assert.equal(route({ text: '#agy refonte architecture migration', labels: [], config: C }).engine, 'agy'));
test('moteurParDefaut claude sans tri', () => assert.equal(route({ text: 'typo', labels: [], config: { ...C, moteurParDefaut: 'claude' } }).engine, 'claude'));
test('accents/casse', () => assert.equal(route({ text: 'SÉCURITÉ et base de données', labels: [], config: C }).engine, 'claude'));
test('long → +1/400 car.', () => assert.equal(route({ text: 'x '.repeat(700), labels: [], config: C }).score, 3));
test('>3 chemins → +2', () => assert.equal(route({ text: 'a.js b.ts c.py d/e.html', labels: [], config: C }).score, 2));
test('mots entiers seulement', () => assert.equal(route({ text: 'puis rends la page rapide', labels: [], config: C }).reason.includes('design'), false));
test('vide → agy', () => assert.equal(route({ text: '', labels: [], config: C }).engine, 'agy'));
test('seuil réglable', () => assert.equal(route({ text: 'api', labels: [], config: { ...C, tri: { ...C.tri, seuil: 5 } } }).engine, 'agy'));
test('raison', () => assert.match(route({ text: 'couleur', labels: [], config: C }).reason, /^Antigravity : design/));

// Revue finale (I2c) : une liste de mots mal typée dans .atelier.json ne doit pas faire planter le tri.
test('liste de mots mal typée ignorée', () => assert.equal(route({ text: 'refonte', labels: [], config: { ...C, tri: { ...C.tri, motsGros: 'refonte', motsDesign: null } } }).engine, 'agy'));
test('label codex', () => assert.equal(route({ text: 'refonte architecture', labels: ['codex'], config: C }).engine, 'codex'));
test('#codex dans le texte', () => assert.deepEqual(route({ text: 'ajoute une page #codex', labels: [], config: C }), { engine: 'codex', score: 0, reason: 'Choix manuel : Codex' }));
test('moteurParDefaut codex', () => assert.equal(route({ text: 'typo', labels: [], config: { ...C, moteurParDefaut: 'codex' } }).reason, 'Moteur par défaut du projet : Codex'));
test('le tri auto ne choisit jamais codex', () => assert.notEqual(route({ text: 'refonte '.repeat(50), labels: [], config: C }).engine, 'codex'));

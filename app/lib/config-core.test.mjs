import { test } from 'node:test';
import assert from 'node:assert/strict';
import { diffConfig, parseWords, mergeConfig } from './config-core.mjs';

const D = { moteurParDefaut: 'auto', tri: { seuil: 3, motsGros: ['a', 'b'] }, claude: { modele: 'sonnet', etapesMax: 15 } };

test('aucune différence → objet vide', () => assert.deepEqual(diffConfig(D, structuredClone(D)), {}));
test('seules les valeurs modifiées', () => assert.deepEqual(diffConfig(D, mergeConfig(D, { claude: { etapesMax: 5 } })), { claude: { etapesMax: 5 } }));
test('tableau modifié → tableau entier', () => assert.deepEqual(diffConfig(D, mergeConfig(D, { tri: { motsGros: ['a'] } })), { tri: { motsGros: ['a'] } }));
test('fusion de la différence = effectif', () => { const eff = mergeConfig(D, { moteurParDefaut: 'claude', tri: { seuil: 4 } }); assert.deepEqual(mergeConfig(D, diffConfig(D, eff)), eff); });
test('mots séparés par virgules ou lignes', () => assert.deepEqual(parseWords(' design, couleur\nmise en page ,, '), ['design', 'couleur', 'mise en page']));

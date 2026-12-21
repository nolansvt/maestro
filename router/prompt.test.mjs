import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildPrompt } from './prompt.mjs';

test('demande + AGENTS.md + journal', () => { const p = buildPrompt({ title: 'T', body: 'B' }); for (const r of [/T/, /B/, /Commence par lire AGENTS\.md/, /Journal/]) assert.match(p, r); });
test('économie', () => assert.match(buildPrompt({ title: 'T' }), /ne lis que les fichiers nécessaires/i));
test('/agent retiré', () => { const p = buildPrompt({ title: 'T', comment: '/agent ajoute des tests' }); assert.match(p, /ajoute des tests/); assert.doesNotMatch(p, /\/agent/); });
test('pas de commit', () => assert.match(buildPrompt({ title: 'T' }), /ne fais ni commit ni push/i));
test('résumé court', () => assert.match(buildPrompt({ title: 'T' }), /5 lignes maximum/));

test('suite sur une PR ouverte : complète le travail déjà présent', () => {
  const p = buildPrompt({ title: 'T', body: 'B', comment: '/agent agrandis le bouton', pr: '5' });
  assert.match(p, /PR #5/);
  assert.match(p, /ne repars pas de zéro/);
  assert.doesNotMatch(buildPrompt({ title: 'T', body: 'B', comment: '/agent x' }), /PR #/);
});

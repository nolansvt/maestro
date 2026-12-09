import { test } from 'node:test';
import assert from 'node:assert/strict';
import { reformulate, nextStep } from './assistant.mjs';
import { fake } from './test-helpers.mjs';

/** Faux Gemini : renvoie `obj` en JSON et garde le dernier prompt envoyé. */
function gemini(obj) {
  const f = async (url, init) => {
    f.lastUrl = String(url);
    f.lastInit = init;
    f.lastPrompt = JSON.parse(init.body).contents.map((c) => c.parts.map((p) => p.text).join('\n')).join('\n');
    return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: JSON.stringify(obj) }] } }] }), { status: 200 });
  };
  return f;
}
const opts = (fetchImpl) => ({ apiKey: 'k', model: 'gemini-test', fetchImpl });

test('reformule', async () => assert.deepEqual(await reformulate('change le bouton', opts(gemini({ title: 'T', body: 'B' }))), { title: 'T', body: 'B' }));
test('question', async () => assert.equal((await nextStep([{ role: 'user', text: 'un site' }], { ...opts(gemini({ type: 'question', question: 'Q ?' })), maxQuestions: 3 })).type, 'question'));
test('limite de questions → issue forcée', async () => { const h = [{ role: 'user', text: 'x' }, ...Array(3).fill({ role: 'assistant', text: 'Q ?' })]; const f = gemini({ type: 'issue', title: 'T', body: 'B' }); await nextStep(h, { ...opts(f), maxQuestions: 3 }); assert.match(f.lastPrompt, /n'en pose plus/); });
test('429 → quota', async () => await assert.rejects(reformulate('x', opts(fake(429))), e => e.kind === 'quota'));
test('400/403 → clé', async () => await assert.rejects(reformulate('x', opts(fake(403))), e => e.kind === 'cle'));

// Compléments.
test('400 → clé', async () => await assert.rejects(reformulate('x', opts(fake(400))), e => e.kind === 'cle'));
test('réseau coupé → reseau', async () => await assert.rejects(reformulate('x', opts(async () => { throw new TypeError('fetch failed'); })), e => e.kind === 'reseau' && /réseau/.test(e.message)));
test('appel Gemini : URL, clé en en-tête, JSON demandé', async () => {
  const f = gemini({ title: 'T', body: 'B' });
  await reformulate('x', opts(f));
  assert.equal(f.lastUrl, 'https://generativelanguage.googleapis.com/v1beta/models/gemini-test:generateContent');
  assert.equal(f.lastInit.headers['x-goog-api-key'], 'k');
  assert.doesNotMatch(f.lastUrl, /k$|key=/);
  assert.equal(JSON.parse(f.lastInit.body).generationConfig.responseMimeType, 'application/json');
});
test('question au-delà de la limite → issue quand même', async () => {
  const h = [{ role: 'user', text: 'Un site vitrine' }, ...Array(3).fill({ role: 'assistant', text: 'Q ?' })];
  const r = await nextStep(h, { ...opts(gemini({ type: 'question', question: 'Encore ?' })), maxQuestions: 3 });
  assert.equal(r.type, 'issue');
  assert.match(r.title, /Un site vitrine/);
});
test('réponse illisible → erreur claire', async () => {
  const f = async () => new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: 'pas du json' }] } }] }), { status: 200 });
  await assert.rejects(reformulate('x', opts(f)), e => e.name === 'AssistantError' && /inattendue/.test(e.message));
});

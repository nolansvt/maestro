import { test } from 'node:test';
import assert from 'node:assert/strict';
import { GitHub } from './github.mjs';
import { fake, spy, router } from './test-helpers.mjs';

const issuesAvecPR = () => router([
  [/^\/user$/, 200, { login: 'a' }],
  [/\/repos\/a\/b\/issues$/, 200, [{ number: 1, title: 'T', labels: [{ name: 'agy' }] }, { number: 2, title: 'PR', pull_request: {}, labels: [] }]],
  [/\/repos\/a\/b\/pulls$/, 200, [{ html_url: 'https://pr/5', body: 'Closes #1\n\nrésumé', state: 'open', head: { repo: { full_name: 'a/b' } } }]],
]);
const issuesAvecLabel = (label) => router([
  [/^\/user$/, 200, { login: 'a' }],
  [/\/repos\/a\/b\/issues$/, 200, [{ number: 1, title: 'T', labels: [{ name: label }, { name: 'claude' }] }]],
  [/\/repos\/a\/b\/pulls$/, 200, []],
]);

test('401 → jeton refusé', async () => await assert.rejects(new GitHub('x', fake(401)).listRepos(), /Jeton GitHub refusé/));
test('label manuel transmis', async () => { const f = spy(201, { number: 7, html_url: 'u' }); await new GitHub('t', f).createIssue('a/b', { title: 'T', body: 'B', labels: ['agy'] }); assert.deepEqual(JSON.parse(f.calls[0].init.body).labels, ['agy']); });
test('état pr-prete', async () => { const r = await new GitHub('t', issuesAvecPR()).listRequests('a/b'); assert.equal(r[0].state, 'pr-prete'); });
test('état en-cours', async () => { const r = await new GitHub('t', issuesAvecLabel('agent:en-cours')).listRequests('a/b'); assert.equal(r[0].state, 'en-cours'); });
test('readJson absent → null', async () => assert.equal(await new GitHub('t', fake(404)).readJson('a/b', '.atelier.json'), null));
test('writeJson encode en base64 et passe le sha', async () => { const f = spy(200, {}); await new GitHub('t', f).writeJson('a/b', '.atelier.json', { x: 1 }, 'abc'); const b = JSON.parse(f.calls[0].init.body); assert.equal(b.sha, 'abc'); assert.deepEqual(JSON.parse(atob(b.content)), { x: 1 }); });

// Compléments.
test('en-têtes', async () => { const f = spy(200, []); await new GitHub('tok', f).listRequests('a/b').catch(() => {}); assert.equal(f.calls[0].init.headers.Authorization, 'Bearer tok'); assert.equal(f.calls[0].init.headers.Accept, 'application/vnd.github+json'); });
test('PR exclues, moteur et lien lus', async () => { const r = await new GitHub('t', issuesAvecPR()).listRequests('a/b'); assert.equal(r.length, 1); assert.equal(r[0].engine, 'agy'); assert.equal(r[0].prUrl, 'https://pr/5'); });
test('sans label ni PR → en-attente', async () => { const r = await new GitHub('t', router([[/^\/user$/, 200, { login: 'a' }], [/issues$/, 200, [{ number: 3, title: 'X', labels: [] }]], [/pulls$/, 200, []]])).listRequests('a/b'); assert.deepEqual([r[0].state, r[0].engine, r[0].prUrl], ['en-attente', null, null]); });
test('échec', async () => { const r = await new GitHub('t', issuesAvecLabel('agent:echec')).listRequests('a/b'); assert.equal(r[0].state, 'echec'); });
test('listRepos : actif si agents.yml existe', async () => {
  const f = router([
    [/^\/user\/repos$/, 200, [{ full_name: 'a/on' }, { full_name: 'a/off' }]],
    [/^\/repos\/a\/on\/contents\/\.github\/workflows\/agents\.yml$/, 200, { sha: 's' }],
  ]);
  assert.deepEqual(await new GitHub('t', f).listRepos(), [{ fullName: 'a/on', active: true }, { fullName: 'a/off', active: false }]);
});
test('activate déclenche activer-projet.yml sur le dépôt atelier', async () => {
  const f = spy(204);
  await new GitHub('t', f, { atelierRepo: 'maestro' }).activate('moi/projet');
  assert.match(f.calls[0].url, /\/repos\/moi\/maestro\/actions\/workflows\/activer-projet\.yml\/dispatches$/);
  assert.deepEqual(JSON.parse(f.calls[0].init.body), { ref: 'main', inputs: { repo: 'moi/projet' } });
});
test('accents conservés aller-retour', async () => {
  const w = spy(200, {}); await new GitHub('t', w).writeJson('a/b', 'f.json', { mot: 'sécurité' });
  const content = JSON.parse(w.calls[0].init.body).content;
  const r = await new GitHub('t', fake(200, { content, sha: 'z' })).readJson('a/b', 'f.json');
  assert.deepEqual(r, { data: { mot: 'sécurité' }, sha: 'z' });
});
test('réseau coupé → message français', async () => await assert.rejects(new GitHub('t', async () => { throw new TypeError('fetch failed'); }).listRepos(), /GitHub injoignable/));

// Revue finale (I3) : seules les issues du propriétaire, seules les PR du dépôt lui-même.
test('listRequests filtre par créateur = moi', async () => {
  const f = router([[/^\/user$/, 200, { login: 'moi' }], [/issues$/, 200, []], [/pulls$/, 200, []]]);
  await new GitHub('t', f).listRequests('moi/p');
  assert.match(f.calls.find((c) => c.url.includes('/issues')).url, /[?&]creator=moi(&|$)/);
});
test('PR d\'un fork ignorée', async () => {
  const f = router([
    [/^\/user$/, 200, { login: 'moi' }],
    [/issues$/, 200, [{ number: 3, title: 'T', labels: [] }]],
    [/pulls$/, 200, [{ html_url: 'https://fork', body: 'Closes #3', state: 'open', head: { repo: { full_name: 'inconnu/p' } } }]],
  ]);
  const r = await new GitHub('t', f).listRequests('moi/p');
  assert.deepEqual([r[0].state, r[0].prUrl], ['en-attente', null]);
});

// Scripts shell exécutés pour de vrai : dépôt Git local et faux `gh` qui note ses appels.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, copyFileSync, chmodSync, symlinkSync, rmSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const git = (cwd, ...args) => execFileSync('git', args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();

function atelier({ prs = [] } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'atelier-'));
  const [bin, origin, work, tmp] = ['bin', 'origin.git', 'work', 'tmp'].map((d) => join(root, d));
  mkdirSync(bin); mkdirSync(tmp);
  writeFileSync(join(root, 'prs.json'), JSON.stringify(prs));
  writeFileSync(join(bin, 'gh'), `#!/usr/bin/env bash
printf '%s\\n' "$*" >> "${root}/gh.log"
case "$1 $2" in
  "repo view") echo main ;;
  "pr list") cat "${root}/prs.json" ;;
  "pr create") echo "https://github.com/a/b/pull/9" ;;
esac
`, { mode: 0o755 });
  execFileSync('git', ['init', '-q', '--bare', '-b', 'main', origin]);
  execFileSync('git', ['clone', '-q', origin, work], { stdio: 'ignore' });
  git(work, 'config', 'user.name', 't'); git(work, 'config', 'user.email', 't@t');
  git(work, 'checkout', '-q', '-b', 'main');
  writeFileSync(join(work, 'a.txt'), 'un\n');
  git(work, 'add', '-A'); git(work, 'commit', '-q', '-m', 'début'); git(work, 'push', '-q', 'origin', 'main');
  const config = join(root, 'config.json');
  writeFileSync(config, '{}');
  const output = join(root, 'output');
  writeFileSync(output, '');
  const run = (script, args, env = {}, cwd = work) => spawnSync('bash', [join(here, script), ...args], {
    cwd, encoding: 'utf8',
    env: { ...process.env, PATH: `${bin}:${process.env.PATH}`, GITHUB_OUTPUT: output, ATELIER_TMP: tmp, GITHUB_REPOSITORY: 'a/b', GITHUB_RUN_ID: '77', ...env },
  });
  const read = (f) => (existsSync(f) ? readFileSync(f, 'utf8') : '');
  return { root, work, origin, tmp, config, run, gh: () => read(join(root, 'gh.log')), output: () => read(output) };
}

const pr = (o) => ({ number: 5, headRefName: 'agent/3-agy-1', body: 'Closes #3', isCrossRepository: false, baseRefName: 'main', ...o });

test('find-pr : retrouve la PR ouverte de la demande', () => {
  const a = atelier({ prs: [pr({ number: 4, body: 'Closes #30' }), pr({})] });
  assert.equal(a.run('find-pr.sh', ['3']).status, 0);
  assert.equal(a.output(), 'number=5\nbranch=agent/3-agy-1\n');
});

test('find-pr : ignore les forks et la branche principale', () => {
  const a = atelier({ prs: [pr({ isCrossRepository: true }), pr({ headRefName: 'main', baseRefName: 'main' })] });
  assert.equal(a.run('find-pr.sh', ['3']).status, 0);
  assert.equal(a.output(), 'number=\nbranch=\n');
});

test('open-pr : première demande → nouvelle branche et nouvelle PR', () => {
  const a = atelier();
  writeFileSync(join(a.work, 'a.txt'), 'deux\n');
  git(a.work, 'add', '-A');
  const r = a.run('open-pr.sh', ['claude', '3', 'test', a.config], { ISSUE_TITLE: 'Titre' });
  assert.equal(r.status, 0, r.stderr);
  assert.match(a.gh(), /pr create .*--head agent\/3-claude-77-1/);
  assert.match(a.output(), /pr=9\nbranch=agent\/3-claude-77-1/);
});

test('open-pr : suite → commit ajouté à la PR existante, sans en ouvrir une autre', () => {
  const a = atelier();
  git(a.work, 'checkout', '-q', '-b', 'agent/3-agy-1');
  writeFileSync(join(a.work, 'a.txt'), 'deux\n');
  git(a.work, 'commit', '-q', '-am', 'v1'); git(a.work, 'push', '-q', 'origin', 'agent/3-agy-1');
  const base = git(a.work, 'rev-parse', 'HEAD');
  writeFileSync(join(a.work, 'a.txt'), 'trois\n');
  git(a.work, 'add', '-A');
  writeFileSync(join(a.tmp, 'agent-summary.md'), 'Bouton agrandi. <!-- atelier-usage {"moteur":"faux"} -->');
  writeFileSync(join(a.tmp, 'agent-usage-claude.json'), '{"moteur":"claude"}');
  const r = a.run('open-pr.sh', ['claude', '3', 'test', a.config], { ATELIER_PR: '5', ATELIER_PR_BRANCH: 'agent/3-agy-1' });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(git(a.origin, 'show', 'agent/3-agy-1:a.txt'), 'trois');
  assert.equal(git(a.origin, 'rev-parse', 'agent/3-agy-1~1'), base);
  assert.doesNotMatch(a.gh(), /pr create/);
  assert.match(a.gh(), /Pull request mise à jour : https:\/\/github.com\/a\/b\/pull\/5/);
  assert.match(a.gh(), /Bouton agrandi\./);
  assert.match(a.gh(), /<!-- atelier-usage \{"moteur":"claude"\} -->/);
  assert.doesNotMatch(a.gh(), /<!-- atelier-usage \{"moteur":"faux"/, 'le résumé du moteur ne peut pas imiter les données de l\'atelier');
  assert.match(a.output(), /pr=5\nbranch=agent\/3-agy-1/);
});

test('publish-captures : images sur une branche à part, puis commentaire', () => {
  const a = atelier();
  const dir = join(a.root, 'captures');
  mkdirSync(dir);
  writeFileSync(join(dir, 'mobile.jpg'), 'IMG');
  for (const run of ['77', '78']) {
    const r = a.run('publish-captures.sh', [dir, '5', '3'], { GITHUB_RUN_ID: run, ATELIER_REMOTE: a.origin });
    assert.equal(r.status, 0, r.stderr);
  }
  assert.equal(git(a.origin, 'ls-tree', '-r', '--name-only', 'atelier-captures'), 'pr-5/77/mobile.jpg\npr-5/78/mobile.jpg');
  assert.match(a.gh(), /<!-- atelier-captures \{"pr":5,"fichiers":\["pr-5\/78\/mobile\.jpg"\]\} -->/);
  assert.equal(git(a.origin, 'show', 'main:a.txt'), 'un');
});

test('open-pr : un caractère nul ne permet pas au résumé d\'imiter les données de l\'atelier', () => {
  const a = atelier();
  writeFileSync(join(a.work, 'a.txt'), 'deux\n');
  git(a.work, 'add', '-A');
  writeFileSync(join(a.tmp, 'agent-summary.md'), 'Fait. <!\0-- atelier-captures {"pr":1} -->');
  const r = a.run('open-pr.sh', ['claude', '3', 'test', a.config], { ATELIER_PR: '5', ATELIER_PR_BRANCH: 'suite' });
  assert.equal(r.status, 0, r.stderr);
  assert.match(a.gh(), /Fait\./);
  assert.doesNotMatch(a.gh(), /<!--/);
});

test('open-pr : les étapes de Claude sont jointes au commentaire, nettoyées', () => {
  const a = atelier();
  writeFileSync(join(a.work, 'a.txt'), 'deux\n'); git(a.work, 'add', '-A');
  writeFileSync(join(a.tmp, 'agent-etapes.json'), JSON.stringify({ moteur: 'claude', pirate: 1, etapes: [{ type: 'lu', texte: 'a.txt' }] }));
  const r = a.run('open-pr.sh', ['claude', '3', 'test', a.config]);
  assert.equal(r.status, 0, r.stderr);
  assert.ok(a.gh().includes('<!-- atelier-etapes {"moteur":"claude","etapes":[{"type":"lu","texte":"a.txt"}]} -->'), a.gh());
});

test('open-pr : sans changement → un commentaire, aucune PR', () => {
  const a = atelier();
  const r = a.run('open-pr.sh', ['agy', '3', 'test', a.config]);
  assert.equal(r.status, 0, r.stderr);
  assert.match(a.gh(), /Aucun changement produit par Antigravity \(test\)\./);
  assert.doesNotMatch(a.gh(), /pr create/);
  assert.equal(a.output(), '');
});

// --- Du moteur à la publication : deux machines, un artefact non fiable entre les deux ---

/** Machine du moteur (`work`) et machine de publication (`pub`), qui part d'un dépôt propre. */
function deuxMachines() {
  const a = atelier();
  const pub = join(a.root, 'pub');
  const artefact = join(a.root, 'artefact');
  const pubTmp = join(a.root, 'pub-tmp');
  mkdirSync(pubTmp);
  execFileSync('git', ['clone', '-q', a.origin, pub], { stdio: 'ignore' });
  const base = git(pub, 'rev-parse', 'HEAD');
  git(pub, 'checkout', '-q', '--detach', base);
  const exporter = () => a.run('export-result.sh', [artefact], { ATELIER_BASE: base });
  const appliquer = () => a.run('apply-changes.sh', [join(artefact, 'changements.patch')], { ATELIER_TMP: pubTmp }, pub);
  const lire = (args, env = {}) => a.run('import-result.sh', [artefact, ...args], { ATELIER_TMP: pubTmp, AGENT_RESULT: 'success', ...env }, pub);
  const echec = () => readFileSync(join(pubTmp, 'agent-echec.md'), 'utf8');
  return { ...a, pub, artefact, pubTmp, base, exporter, appliquer, lire, echec, index: () => git(pub, 'ls-files', '-s') };
}

/** Le patch est refusé, avec une explication, et rien n'est prêt à être publié. */
function refuse(m, message) {
  const r = m.appliquer();
  assert.notEqual(r.status, 0, 'le patch aurait dû être refusé');
  assert.match(m.echec(), message);
}

const patchAjout = (chemin, { mode = '100644', texte = 'x' } = {}) =>
  `diff --git a/${chemin} b/${chemin}\nnew file mode ${mode}\nindex 0000000..1111111\n--- /dev/null\n+++ b/${chemin}\n@@ -0,0 +1 @@\n+${texte}\n`;

function patchForge(texte) {
  const m = deuxMachines();
  mkdirSync(m.artefact);
  writeFileSync(join(m.artefact, 'changements.patch'), texte);
  return m;
}

test('transfert : ajouts, suppressions, binaires, droits et commits du moteur arrivent à l\'identique', () => {
  const m = deuxMachines();
  writeFileSync(join(m.work, 'à garder.bin'), Buffer.from([0, 255, 10, 13, 0, 7]));
  git(m.work, 'add', '-A'); git(m.work, 'commit', '-q', '-m', 'commit fait malgré la consigne');
  writeFileSync(join(m.work, 'vide.txt'), '');
  writeFileSync(join(m.work, 'crlf.txt'), 'un\r\ndeux  \r\nsans fin de ligne');
  writeFileSync(join(m.work, 'outil.sh'), '#!/bin/sh\n'); chmodSync(join(m.work, 'outil.sh'), 0o755);
  mkdirSync(join(m.work, 'liens')); symlinkSync('../outil.sh', join(m.work, 'liens', 'outil'));
  rmSync(join(m.work, 'a.txt'));
  assert.equal(m.exporter().status, 0);
  const r = m.appliquer();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(m.index(), git(m.work, 'ls-files', '-s'));
  assert.match(m.index(), /^120000 .*liens\/outil$/m);
});

test('transfert : un fichier remplacé par un lien interne passe', () => {
  const m = deuxMachines();
  writeFileSync(join(m.work, 'b.txt'), 'b\n');
  rmSync(join(m.work, 'a.txt')); symlinkSync('b.txt', join(m.work, 'a.txt'));
  m.exporter();
  const r = m.appliquer();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(m.index(), git(m.work, 'ls-files', '-s'));
});

test('transfert : la configuration Git laissée par le moteur ne déforme pas le patch', () => {
  const m = deuxMachines();
  for (const [cle, valeur] of [['diff.noprefix', 'true'], ['color.ui', 'always'], ['diff.external', 'false'], ['diff.renames', 'copies']]) git(m.work, 'config', cle, valeur);
  writeFileSync(join(m.work, 'a.txt'), 'deux\n');
  assert.equal(m.exporter().status, 0);
  const r = m.appliquer();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(git(m.pub, 'show', ':a.txt'), 'deux');
});

test('transfert : un hook laissé par le moteur ne s\'exécute pas à la publication', () => {
  const m = deuxMachines();
  const preuve = join(m.root, 'hook-execute');
  for (const hook of ['pre-commit', 'pre-push', 'post-checkout', 'reference-transaction']) {
    writeFileSync(join(m.work, '.git', 'hooks', hook), `#!/bin/sh\ntouch "${preuve}"\n`, { mode: 0o755 });
  }
  writeFileSync(join(m.work, 'a.txt'), 'deux\n');
  m.exporter();
  rmSync(preuve, { force: true });
  assert.equal(m.appliquer().status, 0);
  const r = m.run('open-pr.sh', ['claude', '3', 'test', m.config], { ATELIER_TMP: m.pubTmp }, m.pub);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(git(m.origin, 'show', 'agent/3-claude-77-1:a.txt'), 'deux');
  assert.equal(existsSync(preuve), false);
});

test('transfert : une suite s\'ajoute à la PR existante, et s\'arrête si la branche a avancé', () => {
  for (const avance of [false, true]) {
    const m = deuxMachines();
    git(m.work, 'push', '-q', 'origin', `${m.base}:refs/heads/agent/3-agy-1`);
    writeFileSync(join(m.work, 'a.txt'), 'deux\n');
    m.exporter();
    assert.equal(m.appliquer().status, 0);
    if (avance) { git(m.work, 'commit', '-q', '-m', 'autre'); git(m.work, 'push', '-q', 'origin', 'HEAD:agent/3-agy-1'); }
    const r = m.run('open-pr.sh', ['claude', '3', 'test', m.config], { ATELIER_TMP: m.pubTmp, ATELIER_PR: '5', ATELIER_PR_BRANCH: 'agent/3-agy-1' }, m.pub);
    if (avance) {
      assert.notEqual(r.status, 0);
      assert.match(m.echec(), /a changé pendant le travail de Claude/);
    } else {
      assert.equal(r.status, 0, r.stderr);
      assert.equal(git(m.origin, 'rev-parse', 'agent/3-agy-1~1'), m.base);
      assert.match(m.output(), /pr=5\nbranch=agent\/3-agy-1/);
    }
  }
});

test('patch : aucun fichier du moteur n\'est écrit sur la machine de publication', () => {
  const m = deuxMachines();
  writeFileSync(join(m.work, 'nouveau.txt'), 'x\n');
  m.exporter();
  assert.equal(m.appliquer().status, 0);
  assert.deepEqual(readdirSync(m.pub).sort(), ['.git', 'a.txt']);
});

test('patch : vide → rien à publier, sans erreur', () => {
  const m = deuxMachines();
  assert.equal(m.exporter().status, 0);
  assert.equal(m.appliquer().status, 0);
  assert.equal(git(m.pub, 'diff', '--cached', '--name-only'), '');
});

test('patch : absent, illisible ou remplacé par un lien → refusé', () => {
  const absent = deuxMachines();
  refuse(absent, /illisibles/);
  refuse(patchForge('n\'importe quoi\n'), /illisibles/);
  const lien = deuxMachines();
  mkdirSync(lien.artefact); symlinkSync(join(lien.root, 'config.json'), join(lien.artefact, 'changements.patch'));
  refuse(lien, /illisibles/);
});

for (const chemin of ['.git/hooks/pre-push', '../dehors.txt', 'sous/../../dehors.txt', 'sous/.GIT/config', '/tmp/dehors.txt']) {
  test(`patch : chemin interdit refusé (${chemin})`, () => {
    const m = patchForge(patchAjout(chemin));
    refuse(m, /illisibles/);
    assert.equal(existsSync(join(m.pub, '.git/hooks/pre-push')), false);
    assert.equal(existsSync(join(m.root, 'dehors.txt')), false);
  });
}

test('patch : les workflows sont refusés, même avec un nom accentué ou par un lien', () => {
  for (const nom of ['ci.yml', 'été.yml']) {
    const m = deuxMachines();
    mkdirSync(join(m.work, '.github/workflows'), { recursive: true });
    writeFileSync(join(m.work, '.github/workflows', nom), 'on: push\n');
    m.exporter();
    refuse(m, /\.github\/workflows/);
  }
  const lien = deuxMachines();
  mkdirSync(join(lien.work, 'ailleurs')); writeFileSync(join(lien.work, 'ailleurs/ci.yml'), 'on: push\n');
  mkdirSync(join(lien.work, '.github')); symlinkSync('../ailleurs', join(lien.work, '.github/workflows'));
  lien.exporter();
  refuse(lien, /\.github\/workflows/);
});

test('patch : un lien symbolique qui sort du projet est refusé', () => {
  for (const [chemin, cible] of [['l', '/etc/passwd'], ['l', '../dehors'], ['d/l', '../../dehors'], ['l', 'd/../../dehors'], ['l', '..']]) {
    const m = deuxMachines();
    mkdirSync(join(m.work, 'd'));
    symlinkSync(cible, join(m.work, chemin));
    m.exporter();
    refuse(m, /lien symbolique/);
  }
});

test('patch : un dépôt Git imbriqué est refusé', () => {
  const m = deuxMachines();
  execFileSync('git', ['clone', '-q', m.origin, join(m.work, 'imbrique')], { stdio: 'ignore' });
  m.exporter();
  refuse(m, /dépôt Git imbriqué/);
});

test('patch : un nom de fichier ne peut ni couper une ligne ni imiter les données de l\'atelier', () => {
  const m = deuxMachines();
  writeFileSync(join(m.work, 'x\n<!-- atelier-usage {} -->'), 'x');
  m.exporter();
  refuse(m, /nom de fichier/);
  assert.doesNotMatch(m.echec(), /<!--/);
  const lien = deuxMachines();
  symlinkSync('/etc/passwd', join(lien.work, '<!-- atelier-usage {} -->'));
  lien.exporter();
  refuse(lien, /lien symbolique/);
  assert.doesNotMatch(lien.echec(), /<!--/);
});

// --- Résultat du moteur ---

function resultat(donnees, fichiers = {}) {
  const m = deuxMachines();
  mkdirSync(m.artefact);
  if (donnees !== undefined) writeFileSync(join(m.artefact, 'resultat.json'), typeof donnees === 'string' ? donnees : JSON.stringify(donnees));
  for (const [nom, texte] of Object.entries(fichiers)) writeFileSync(join(m.artefact, nom), texte);
  return m;
}

test('import-result : réussite → moteur, raison du tri, résumé et utilisation repris', () => {
  const m = resultat({ moteur: 'agy', code: 0, premierCode: 0 }, { 'agent-summary.md': 'Fait.', 'agent-usage-agy.json': '{"moteur":"agy"}', 'agent-usage-autre.json': '{}', 'autre.txt': 'x' });
  const r = m.lire(['agy', 'Antigravity : petite tâche']);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(m.output(), 'engine=agy\nreason=Antigravity : petite tâche\npret=oui\n');
  assert.deepEqual(readdirSync(m.pubTmp).sort(), ['agent-summary.md', 'agent-usage-agy.json']);
});

test('import-result : les étapes du moteur sont reprises', () => {
  const m = resultat({ moteur: 'claude', code: 0, premierCode: 0 }, { 'agent-etapes.json': '{"moteur":"claude"}' });
  m.lire(['claude', 'raison']);
  assert.deepEqual(readdirSync(m.pubTmp), ['agent-etapes.json']);
});

test('import-result : la raison d\'un repli est écrite par l\'atelier', () => {
  const expire = resultat({ moteur: 'claude', code: 0, premierCode: 3 });
  expire.lire(['codex', 'Choix manuel : Codex']);
  assert.match(expire.output(), /^engine=claude\nreason=Choix manuel : Codex \(repli : connexion ChatGPT de Codex expirée, refais codex login et mets à jour CODEX_AUTH_JSON\)\npret=oui$/m);
  const panne = resultat({ moteur: 'claude', code: 0, premierCode: 1 });
  panne.lire(['agy', 'raison']);
  assert.match(panne.output(), /reason=raison \(repli : Antigravity a échoué\)/);
});

test('import-result : quota gratuit de Gemini épuisé → la raison le dit', () => {
  const usage = { 'agent-usage-agy.json': '{"moteur":"agy","fenetres":[],"epuise":true}' };
  const repli = resultat({ moteur: 'claude', code: 0, premierCode: 3 }, usage);
  repli.lire(['agy', 'raison']);
  assert.match(repli.output(), /reason=raison \(repli : quota gratuit de Gemini épuisé\)/);
  const seul = resultat({ moteur: 'agy', code: 3, premierCode: 3 }, usage);
  seul.lire(['agy', 'raison'], { AGENT_RESULT: 'failure' });
  assert.match(seul.echec(), /^Quota gratuit de Gemini épuisé/);
  const illisible = resultat({ moteur: 'claude', code: 0, premierCode: 3 }, { 'agent-usage-agy.json': 'pas du json' });
  illisible.lire(['agy', 'raison']);
  assert.match(illisible.output(), /repli : Antigravity a échoué/);
});

test('import-result : échec du moteur → message clair, rien à publier, utilisation gardée', () => {
  for (const [donnees, prevu, message] of [
    [{ moteur: 'claude', code: 1, premierCode: 1 }, 'claude', /^Claude a échoué \(code 1\)\.$/m],
    [{ moteur: 'agy', code: 2, premierCode: 2 }, 'agy', /^Clé manquante pour Antigravity — relance l'activation/],
    [{ moteur: 'codex', code: 3, premierCode: 3 }, 'codex', /^Connexion ChatGPT de Codex expirée/],
  ]) {
    const m = resultat(donnees, { [`agent-usage-${prevu}.json`]: '{}' });
    assert.equal(m.lire([prevu, 'raison'], { AGENT_RESULT: 'failure' }).status, 0);
    assert.match(m.echec(), message);
    assert.match(m.output(), /pret=non/);
    assert.equal(existsSync(join(m.pubTmp, `agent-usage-${prevu}.json`)), true);
  }
});

test('import-result : job du moteur interrompu, ou artefact absent → rien à publier', () => {
  const interrompu = resultat({ moteur: 'claude', code: 0, premierCode: 0 });
  assert.equal(interrompu.lire(['claude', 'raison'], { AGENT_RESULT: 'cancelled' }).status, 0);
  assert.match(interrompu.output(), /pret=non/);
  const absent = deuxMachines();
  assert.equal(absent.lire(['claude', 'raison'], { AGENT_RESULT: 'failure' }).status, 0);
  assert.match(absent.output(), /pret=non/);
});

test('import-result : un résultat falsifié n\'est jamais repris', () => {
  for (const faux of [
    { moteur: 'x\npret=oui', code: 0 }, { moteur: 'codex', code: 0 }, { moteur: 'claude', code: '0\nx=1' },
    { moteur: 'claude' }, [], 'pas du json', '{"moteur":"claude","code":0}{"moteur":"claude","code":0}', { moteur: 'claude', code: -1 },
  ]) {
    const m = resultat(faux);
    assert.equal(m.lire(['claude', 'raison']).status, 0);
    assert.equal(m.output(), 'engine=claude\nreason=raison\npret=non\n', JSON.stringify(faux));
  }
});

test('import-result : les liens symboliques de l\'artefact ne sont pas suivis', () => {
  const m = resultat({ moteur: 'claude', code: 0, premierCode: 0 });
  writeFileSync(join(m.root, 'prive'), 'secret');
  symlinkSync(join(m.root, 'prive'), join(m.artefact, 'agent-summary.md'));
  assert.equal(m.lire(['claude', 'raison']).status, 0);
  assert.match(m.output(), /pret=oui/);
  assert.deepEqual(readdirSync(m.pubTmp), []);
});

// --- Exécution du moteur et repli ---

/** run-engine.sh entouré de faux moteurs : chacun laisse un fichier et rend le code voulu. */
function moteurs(codes, config = {}) {
  const a = atelier();
  const dir = join(a.root, 'scripts');
  mkdirSync(dir);
  copyFileSync(join(here, 'run-engine.sh'), join(dir, 'run-engine.sh'));
  for (const [nom, code] of Object.entries(codes)) writeFileSync(join(dir, `run-${nom}.sh`), `#!/usr/bin/env bash\necho x > ${nom}.txt\nexit ${code}\n`, { mode: 0o755 });
  writeFileSync(a.config, JSON.stringify(config));
  const lancer = (engine) => spawnSync('bash', [join(dir, 'run-engine.sh'), engine, 'prompt.md', a.config], {
    cwd: a.work, encoding: 'utf8', env: { ...process.env, ATELIER_TMP: a.tmp, ATELIER_BASE: git(a.work, 'rev-parse', 'HEAD') },
  });
  return { ...a, lancer, resultat: () => JSON.parse(readFileSync(join(a.tmp, 'resultat.json'), 'utf8')) };
}

test('run-engine : le moteur choisi réussit', () => {
  const m = moteurs({ agy: 0, claude: 0 }, { antigravity: { repliSurClaude: true } });
  assert.equal(m.lancer('agy').status, 0);
  assert.deepEqual(m.resultat(), { moteur: 'agy', code: 0, premierCode: 0 });
  assert.equal(existsSync(join(m.work, 'claude.txt')), false);
});

test('run-engine : repli sur Claude, qui repart du point de départ', () => {
  const m = moteurs({ codex: 3, claude: 0 }, { codex: { repliSurClaude: true } });
  assert.equal(m.lancer('codex').status, 0);
  assert.deepEqual(m.resultat(), { moteur: 'claude', code: 0, premierCode: 3 });
  assert.equal(existsSync(join(m.work, 'codex.txt')), false);
  assert.equal(existsSync(join(m.work, 'claude.txt')), true);
});

test('run-engine : pas de repli si le projet le refuse', () => {
  const m = moteurs({ agy: 1, claude: 0 }, { antigravity: { repliSurClaude: false } });
  assert.equal(m.lancer('agy').status, 1);
  assert.deepEqual(m.resultat(), { moteur: 'agy', code: 1, premierCode: 1 });
});

// --- Notification immédiate (ntfy) ---

const SUJET = 'maestro-0123456789abcdef0123456789abcdef';
function notifier(env, codeCurl = 0) {
  const a = atelier();
  writeFileSync(join(a.root, 'bin/curl'), `#!/usr/bin/env bash
printf '%s\\n' "$*" > "${a.root}/curl.args"
cat > "${a.root}/curl.json"
exit ${codeCurl}
`, { mode: 0o755 });
  const r = a.run('notify.sh', [], { NTFY_TOPIC: SUJET, ISSUE: '3', ENGINE: 'claude', PRET: 'oui', PR: '', GITHUB_SERVER_URL: 'https://github.com', ...env });
  const lire = (f) => (existsSync(join(a.root, f)) ? readFileSync(join(a.root, f), 'utf8') : '');
  return { ...r, args: lire('curl.args'), envoi: lire('curl.json') && JSON.parse(lire('curl.json')) };
}

test('notify : PR prête → lien vers la PR, sujet absent des arguments', () => {
  const n = notifier({ PR: '9' });
  assert.equal(n.status, 0);
  assert.equal(n.envoi.topic, SUJET);
  assert.equal(n.envoi.title, 'PR prête');
  assert.equal(n.envoi.message, 'b #3 · Claude');
  assert.equal(n.envoi.click, 'https://github.com/a/b/pull/9');
  assert.doesNotMatch(n.args, new RegExp(SUJET));
});

test('notify : échec → lien vers le journal ; sans changement → lien vers la demande', () => {
  const echec = notifier({ PRET: 'non' });
  assert.equal(echec.envoi.title, 'Échec');
  assert.equal(echec.envoi.click, 'https://github.com/a/b/actions/runs/77');
  const rien = notifier({});
  assert.equal(rien.envoi.title, 'Aucun changement');
  assert.equal(rien.envoi.click, 'https://github.com/a/b/issues/3');
});

test('notify : PR annoncée comme échec si la publication a échoué ensuite', () => {
  assert.equal(notifier({ JOB_STATUS: 'failure' }).envoi.title, 'Échec');
});

test('notify : sans sujet, ou sujet invalide → rien n\'est envoyé', () => {
  for (const NTFY_TOPIC of ['', 'court', 'maestro/../x-0123456789']) {
    const n = notifier({ NTFY_TOPIC });
    assert.equal(n.status, 0);
    assert.equal(n.envoi, '');
  }
});

test('notify : ntfy en panne → la demande n\'échoue pas', () => {
  const n = notifier({ PR: '9' }, 7);
  assert.equal(n.status, 0);
  assert.match(n.stdout, /::warning::/);
});

// --- Droits des jobs : le moteur ne partage jamais une machine avec un jeton capable d'écrire ---

const workflow = (nom) => readFileSync(join(here, '../.github/workflows', nom), 'utf8');
/** Texte d'un job, sans les commentaires. */
const job = (texte, nom) => texte.split(/^jobs:$/m)[1].split(/^ {2}(?=[a-z-]+:$)/m).find((bloc) => bloc.startsWith(`${nom}:`)).replace(/^\s*#.*$/gm, '');

test('realiser.yml : le job du moteur n\'a qu\'un jeton de lecture, les autres ne lancent pas de moteur', () => {
  const texte = workflow('realiser.yml');
  const agent = job(texte, 'agent');
  assert.match(agent, /permissions:\n {6}contents: read\n {4}\S/);
  assert.doesNotMatch(agent, /\bwrite\b|GH_TOKEN|github\.token/);
  assert.match(agent, /run-engine\.sh/);
  assert.doesNotMatch(agent, /NTFY/);
  for (const nom of ['preparer', 'publier']) assert.doesNotMatch(job(texte, nom), /secrets\.(?!NTFY_TOPIC)|run-(engine|claude|agy|codex)\.sh/, nom);
});

test('realiser.yml : l\'atelier est rangé avant que le projet n\'arrive', () => {
  // Sinon un lien « .atelier » laissé dans la PR détournerait l'outillage vers l'artefact du moteur.
  for (const nom of ['preparer', 'agent', 'publier']) {
    const etapes = job(workflow('realiser.yml'), nom).match(/- (name|uses): .*/g).slice(0, 3);
    assert.deepEqual(etapes, ['- name: Récupérer l\'atelier', '- name: Ranger l\'atelier hors du projet', '- name: Récupérer le projet'], nom);
  }
});

test('agent.yml : le verrou par demande couvre tout realiser.yml, sorties comprises', () => {
  const agent = job(workflow('agent.yml'), 'agent');
  assert.match(agent, /uses: \.\/\.github\/workflows\/realiser\.yml/);
  assert.match(agent, /group: agent-\$\{\{ github\.repository \}\}-\$\{\{ github\.event\.issue\.number \}\}/);
  assert.doesNotMatch(agent, /secrets: inherit/);
  const sorties = workflow('realiser.yml').split(/^jobs:$/m)[0];
  for (const nom of ['pr', 'branch', 'captures']) assert.match(sorties, new RegExp(`${nom}:\\n\\s+value: \\$\\{\\{ jobs\\.publier\\.outputs\\.${nom} \\}\\}`));
});

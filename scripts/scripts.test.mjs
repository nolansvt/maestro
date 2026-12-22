// Scripts shell exécutés pour de vrai : dépôt Git local et faux `gh` qui note ses appels.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from 'node:fs';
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
  const run = (script, args, env = {}) => spawnSync('bash', [join(here, script), ...args], {
    cwd: work, encoding: 'utf8',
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
  writeFileSync(join(a.tmp, 'agent-summary.md'), 'Bouton agrandi. <!-- atelier-usage {"moteur":"faux"} -->');
  writeFileSync(join(a.tmp, 'agent-usage-claude.json'), '{"moteur":"claude"}');
  const r = a.run('open-pr.sh', ['claude', '3', 'test', a.config], { ATELIER_BASE: base, ATELIER_PR: '5', ATELIER_PR_BRANCH: 'agent/3-agy-1' });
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

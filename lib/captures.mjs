// Captures d'écran d'une PR web : compile si besoin, sert le site, le photographie avec Chrome.
// Aucune dépendance : Chrome est piloté par son protocole de débogage (WebSocket, Node 22+).
import { spawn, execSync } from 'node:child_process';
import { createServer } from 'node:http';
import { existsSync, readFileSync, mkdtempSync, mkdirSync, writeFileSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, extname, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as sleep } from 'node:timers/promises';

const SCREENS = [
  { name: 'mobile', width: 390, height: 844, scale: 2, mobile: true },
  { name: 'ordinateur', width: 1280, height: 800, scale: 1, mobile: false },
];
const OUTPUT_DIRS = ['dist', 'build', 'out', '.output/public', 'dist/browser'];
const STATIC_DIRS = ['.', 'docs', 'public', 'dist'];
const WEB_PACKAGES = ['vite', 'next', 'nuxt', 'astro', 'react-scripts', 'react-dom', 'vue', 'svelte', '@sveltejs/kit', '@angular/core', 'gatsby', 'parcel', 'webpack-dev-server', '@11ty/eleventy', 'solid-js', 'preact'];
const STEP_TIMEOUT_MS = 10 * 60_000;
const START_TIMEOUT_MS = 60_000;
const SETTLE_MS = 2_000;
const MIMES = {
  '.html': 'text/html; charset=utf-8', '.css': 'text/css', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
  '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.gif': 'image/gif', '.webp': 'image/webp',
  '.ico': 'image/x-icon', '.woff': 'font/woff', '.woff2': 'font/woff2', '.wasm': 'application/wasm',
};

/** « web », « natif » ou « » selon les fichiers du projet et ses réglages. */
export function captureKind(files, config, pkg = {}) {
  const { web = true, natif = false } = config?.captures ?? {};
  if (files.some((f) => /\.(xcodeproj|xcworkspace)\/|(^|\/)project\.yml$/.test(f))) return natif ? 'natif' : '';
  // Un paquet Node peut être un outil ou une API : sans signe d'un site, il n'y a rien à photographier.
  const packages = Object.keys({ ...pkg.dependencies, ...pkg.devDependencies });
  const hasSite = files.some((f) => /^(index|docs\/index|public\/index|dist\/index)\.html$/.test(f))
    || (pkg.scripts?.build && packages.some((name) => WEB_PACKAGES.includes(name)));
  return web && hasSite ? 'web' : '';
}

/** Commandes à lancer avant de servir le site ({} pour une page statique). */
export function webPlan(dir) {
  const file = join(dir, 'package.json');
  if (!existsSync(file) || !JSON.parse(readFileSync(file, 'utf8')).scripts?.build) return {};
  const has = (name) => existsSync(join(dir, name));
  if (has('pnpm-lock.yaml')) return { install: 'npx --yes pnpm install --frozen-lockfile', build: 'npx --yes pnpm run build' };
  if (has('yarn.lock')) return { install: 'npx --yes yarn install --frozen-lockfile', build: 'npx --yes yarn run build' };
  if (has('bun.lock') || has('bun.lockb')) return { install: 'npx --yes bun install --frozen-lockfile', build: 'npx --yes bun run build' };
  return { install: has('package-lock.json') ? 'npm ci' : 'npm install', build: 'npm run build' };
}

/** Sert un dossier ; une route sans extension renvoie index.html, comme pour une application monopage. */
export async function serve(root) {
  const server = createServer((req, res) => {
    let path;
    try { path = normalize('/' + decodeURIComponent(new URL(req.url, 'http://x').pathname)); } catch { res.writeHead(400).end(); return; }
    let file = join(root, path);
    if (existsSync(file) && statSync(file).isDirectory()) file = join(file, 'index.html');
    if (!existsSync(file) && !extname(path)) file = join(root, 'index.html');
    if (!existsSync(file)) { res.writeHead(404).end(); return; }
    res.writeHead(200, { 'content-type': MIMES[extname(file).toLowerCase()] ?? 'application/octet-stream' }).end(readFileSync(file));
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  return { url: `http://127.0.0.1:${server.address().port}`, close: () => server.close() };
}

/** Site prêt à photographier : dossier statique, dossier compilé, sinon serveur du projet (Next.js…). */
async function openSite(dir) {
  const plan = webPlan(dir);
  for (const command of [plan.install, plan.build].filter(Boolean)) {
    execSync(command, { cwd: dir, stdio: 'inherit', timeout: STEP_TIMEOUT_MS });
  }
  const scripts = plan.build ? JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8')).scripts : {};
  // Une compilation qui ne produit que des styles laisse la page à sa place d'origine.
  const dirs = !plan.build ? STATIC_DIRS : scripts.start ? OUTPUT_DIRS : [...OUTPUT_DIRS, ...STATIC_DIRS];
  const page = dirs.map((d) => join(dir, d)).find((d) => existsSync(join(d, 'index.html')));
  if (page) return serve(page);
  if (!scripts.start) throw new Error('aucune page index.html à montrer');

  const port = 4173;
  const child = spawn('npm', ['start'], { cwd: dir, stdio: 'inherit', detached: true, env: { ...process.env, PORT: String(port) } });
  const url = `http://127.0.0.1:${port}`;
  const close = () => { try { process.kill(-child.pid); } catch { /* déjà arrêté */ } };
  for (const end = Date.now() + START_TIMEOUT_MS; Date.now() < end; await sleep(1000)) {
    if (await fetch(url).then((r) => r.status < 500, () => false)) return { url, close };
  }
  close();
  throw new Error('le site compilé n\'a pas démarré');
}

const chromePath = () => ['/usr/bin/google-chrome', '/usr/bin/chromium', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'].find(existsSync);

async function launchChrome() {
  const binary = chromePath();
  if (!binary) throw new Error('Chrome est introuvable');
  const profile = mkdtempSync(join(tmpdir(), 'chrome-'));
  const child = spawn(binary, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--no-first-run', '--no-sandbox', '--hide-scrollbars', 'about:blank'], { stdio: 'ignore' });
  const portFile = join(profile, 'DevToolsActivePort');
  for (const end = Date.now() + START_TIMEOUT_MS; Date.now() < end; await sleep(200)) {
    if (existsSync(portFile) && readFileSync(portFile, 'utf8').includes('\n')) {
      return { port: readFileSync(portFile, 'utf8').split('\n')[0], close: () => child.kill() };
    }
  }
  child.kill();
  throw new Error('Chrome n\'a pas démarré');
}

async function shoot(port, url, screen) {
  const target = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: 'PUT' })).json();
  const socket = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = () => reject(new Error('Chrome refuse la connexion')); });
  const pending = new Map();
  let id = 0;
  let loaded;
  const load = new Promise((resolve) => { loaded = resolve; });
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    if (message.method === 'Page.loadEventFired') loaded();
    pending.get(message.id)?.(message);
  };
  const call = (method, params = {}) => new Promise((resolve, reject) => {
    pending.set(++id, (m) => (m.error ? reject(new Error(m.error.message)) : resolve(m.result)));
    socket.send(JSON.stringify({ id, method, params }));
  });
  await call('Page.enable');
  await call('Emulation.setDeviceMetricsOverride', { width: screen.width, height: screen.height, deviceScaleFactor: screen.scale, mobile: screen.mobile });
  await call('Page.navigate', { url });
  await Promise.race([load, sleep(START_TIMEOUT_MS / 2)]);
  await sleep(SETTLE_MS); // polices, animations d'entrée, premier rendu JavaScript
  const { data } = await call('Page.captureScreenshot', { format: 'jpeg', quality: 72 });
  socket.close();
  return Buffer.from(data, 'base64');
}

export async function captureWeb(dir, out) {
  mkdirSync(out, { recursive: true });
  const site = await openSite(dir);
  try {
    const chrome = await launchChrome();
    try {
      for (const screen of SCREENS) writeFileSync(join(out, `${screen.name}.jpg`), await shoot(chrome.port, site.url, screen));
    } finally { chrome.close(); }
  } finally { site.close(); }
}

// CLI : node lib/captures.mjs kind <config.json> [package.json] (liste de fichiers sur l'entrée standard)
//       node lib/captures.mjs web <projet> <sortie>
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [command, ...args] = process.argv.slice(2);
  if (command === 'kind') {
    let pkg = {};
    try { pkg = JSON.parse(readFileSync(args[1] ?? 'package.json', 'utf8')) ?? {}; } catch { /* absent ou illisible : pas de site à compiler */ }
    console.log(captureKind(readFileSync(0, 'utf8').split('\n').filter(Boolean), JSON.parse(readFileSync(args[0], 'utf8')), pkg));
  } else if (command === 'web') {
    await captureWeb(args[0], args[1]).then(() => process.exit(0), (e) => { console.error(`Capture impossible : ${e.message}`); process.exit(1); });
  } else {
    console.error('usage : node lib/captures.mjs kind|web …');
    process.exit(2);
  }
}

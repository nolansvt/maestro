// Tri d'une demande entre Claude et Antigravity, selon la config fusionnée.
// Codex n'est jamais choisi par le tri : seulement à la main (label, #codex) ou par défaut du projet.
import { readFileSync, appendFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const NAMES = { claude: 'Claude', agy: 'Antigravity', codex: 'Codex' };

/** Minuscules, sans accents. */
export const normalize = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();

const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** Mots (ou expressions) de la liste présents dans le texte, en mots entiers. */
function found(normText, words) {
  if (!Array.isArray(words)) return [];
  return words.filter((w) => {
    const n = normalize(w).trim();
    return n && new RegExp(`(^|[^a-z0-9])${escape(n)}($|[^a-z0-9])`).test(normText);
  });
}

const PATH = /\S+\.\w{1,5}\b|\S+\/\S+/;
const countPaths = (text) => text.split(/\s+/).filter((t) => t && PATH.test(t)).length;

const engineOf = (v) => {
  const n = normalize(v).trim();
  if (n === 'claude') return 'claude';
  if (n === 'agy' || n === 'antigravity') return 'agy';
  if (n === 'codex') return 'codex';
  return null;
};

export function route({ text = '', labels = [], config }) {
  const tri = config?.tri ?? {};
  const raw = String(text ?? '');
  const norm = normalize(raw);

  // 1. Choix manuel : label, puis #claude / #agy / #codex dans le texte.
  const tag = norm.match(/(?:^|\s)#(claude|agy|antigravity|codex)\b/);
  const manual = labels.map(engineOf).find(Boolean) ?? (tag ? engineOf(tag[1]) : null);
  if (manual) return { engine: manual, score: 0, reason: `Choix manuel : ${NAMES[manual]}` };

  // 2. Moteur imposé par les réglages.
  const forced = engineOf(config?.moteurParDefaut);
  if (forced) return { engine: forced, score: 0, reason: `Moteur par défaut du projet : ${NAMES[forced]}` };

  // 3. Design → Antigravity, même pour une grosse tâche.
  if (tri.designVersAntigravity) {
    const design = found(norm, tri.motsDesign);
    if (design.length) return { engine: 'agy', score: 0, reason: `Antigravity : design (${design.join(', ')})` };
  }

  // 4. Score.
  const gros = found(norm, tri.motsGros);
  const petits = found(norm, tri.motsPetits);
  const paths = countPaths(raw);
  const score = 3 * gros.length - 2 * petits.length + Math.floor(raw.length / 400) + (paths > 3 ? 2 : 0);
  const seuil = Number.isFinite(tri.seuil) ? tri.seuil : 3;
  const details = (words, cmp) => [...(words.length ? [words.join(', ')] : []), `score ${score} ${cmp} ${seuil}`].join(' ; ');
  return score >= seuil
    ? { engine: 'claude', score, reason: `Claude : grosse tâche (${details(gros, '≥')})` }
    : { engine: 'agy', score, reason: `Antigravity : petite tâche (${details(petits, '<')})` };
}

// CLI : node router/route.mjs <config.json> ; lit ISSUE_TEXT et ISSUE_LABELS (séparés par des virgules).
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const configPath = process.argv[2];
  if (!configPath) {
    console.error('usage : node router/route.mjs <config.json>');
    process.exit(2);
  }
  const config = JSON.parse(readFileSync(configPath, 'utf8'));
  const labels = (process.env.ISSUE_LABELS ?? '').split(',').map((l) => l.trim()).filter(Boolean);
  const result = route({ text: process.env.ISSUE_TEXT ?? '', labels, config });
  if (process.env.GITHUB_OUTPUT) {
    appendFileSync(process.env.GITHUB_OUTPUT, `engine=${result.engine}\nscore=${result.score}\nreason=${result.reason.replace(/\n/g, ' ')}\n`);
  } else {
    process.stdout.write(JSON.stringify(result) + '\n');
  }
}

// Ce que Claude a fait pendant une demande, tiré du flux de sa CLI : { moteur, duree? (s), etapes: [{ type, texte }], omises? }
// L'app l'affiche dans la demande ; le commentaire qui le porte est public si le dépôt l'est.
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const TYPES = ['note', 'lu', 'recherche', 'modifie', 'cree', 'commande'];
const MAX_ETAPES = 60;
const MAX_TEXTE = 300;
const CLES = /\b(?:sk-[\w-]{10,}|gh[a-z]_\w{20,}|github_pat_\w{20,}|AIza[\w-]{20,})/g;

/** Lignes JSON lisibles ; une ligne coupée ou étrangère est ignorée. */
const jsonLines = (text) => String(text ?? '').split('\n').flatMap((line) => {
  try { return line.trim().startsWith('{') ? [JSON.parse(line)] : []; } catch { return []; }
});

const premiereLigne = (text) => String(text ?? '').trim().split('\n')[0];

/** Une ligne, sans caractère de contrôle ni clé reconnaissable. */
const propre = (text) => text.replace(/[\u0000-\u001f\u007f]+/g, ' ').trim().replace(CLES, '•••').slice(0, MAX_TEXTE);

/** Étape d'un appel d'outil ; les outils internes (liste de tâches…) n'en donnent pas. */
function etapeOutil({ name, input = {} }, racine) {
  const chemin = (p) => { const s = String(p ?? ''); return racine && s.startsWith(`${racine}/`) ? s.slice(racine.length + 1) : s; };
  switch (name) {
    case 'Read': return { type: 'lu', texte: chemin(input.file_path) };
    case 'Edit': case 'MultiEdit': return { type: 'modifie', texte: chemin(input.file_path) };
    case 'NotebookEdit': return { type: 'modifie', texte: chemin(input.notebook_path) };
    case 'Write': return { type: 'cree', texte: chemin(input.file_path) };
    case 'Grep': case 'Glob': return { type: 'recherche', texte: String(input.pattern ?? '') };
    case 'WebSearch': return { type: 'recherche', texte: String(input.query ?? '') };
    case 'WebFetch': return { type: 'recherche', texte: String(input.url ?? '') };
    case 'Bash': return { type: 'commande', texte: input.description || premiereLigne(input.command) };
    default: return null;
  }
}

/** Sortie de `claude -p --output-format stream-json --verbose`. */
export function fromClaudeStream(text) {
  const events = jsonLines(text);
  const racine = events.find((e) => e.type === 'system' && e.cwd)?.cwd;
  const result = events.findLast((e) => e.type === 'result');
  const resume = String(result?.result ?? '').trim();
  const blocs = events.filter((e) => e.type === 'assistant' && Array.isArray(e.message?.content)).flatMap((e) => e.message.content);
  const etapes = blocs
    .map((b) => {
      if (b?.type === 'tool_use') return etapeOutil(b, racine);
      // Le dernier message est le résumé, déjà publié à part.
      return b?.type === 'text' && b.text.trim() !== resume ? { type: 'note', texte: b.text.trim() } : null;
    })
    .filter((e) => e?.texte)
    .filter((e, i, tout) => i === 0 || e.type !== tout[i - 1].type || e.texte !== tout[i - 1].texte);
  const ms = result?.duration_ms;
  return { moteur: 'claude', ...(Number.isFinite(ms) ? { duree: Math.round(ms / 1000) } : {}), etapes };
}

/** Réduit aux champs attendus, ou null s'il n'y a rien à montrer : le fichier vient de la machine du moteur. */
export function nettoyer(raw) {
  if (raw?.moteur !== 'claude' || !Array.isArray(raw.etapes)) return null;
  const toutes = raw.etapes
    .filter((e) => TYPES.includes(e?.type) && typeof e.texte === 'string')
    .map((e) => ({ type: e.type, texte: propre(e.texte) }))
    .filter((e) => e.texte);
  if (toutes.length === 0) return null;
  const omises = Math.max(0, toutes.length - MAX_ETAPES);
  return {
    moteur: raw.moteur,
    ...(Number.isInteger(raw.duree) && raw.duree >= 0 ? { duree: raw.duree } : {}),
    etapes: toutes.slice(omises),
    ...(omises > 0 ? { omises } : {}),
  };
}

/** Commentaire HTML invisible, relu par l'app. */
export function marker(etapes) {
  const json = JSON.stringify(etapes).replace(/</g, '\\u003c').replace(/>/g, '\\u003e');
  return `<!-- atelier-etapes ${json} -->`;
}

// CLI : node lib/etapes.mjs claude <flux.jsonl> <etapes.json>
//       node lib/etapes.mjs marker <etapes.json>
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [kind, input, output] = process.argv.slice(2);
  const text = input && existsSync(input) ? readFileSync(input, 'utf8') : '';
  if (kind === 'claude' && output) {
    writeFileSync(output, JSON.stringify(fromClaudeStream(text)));
  } else if (kind === 'marker') {
    try {
      const etapes = text ? nettoyer(JSON.parse(text)) : null;
      if (etapes) console.log(marker(etapes));
    } catch (e) { console.error(`Étapes illisibles : ${e.name}`); }
  } else {
    console.error('usage : node lib/etapes.mjs claude|marker …');
    process.exit(2);
  }
}

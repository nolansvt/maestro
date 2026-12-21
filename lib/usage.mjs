// Utilisation réelle des moteurs, telle que leurs CLI officielles la donnent.
// Relevé : { moteur, releve, tokens?, fenetres: [{ minutes, utilise (%), reset (epoch s) }], epuise? }
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const CLAUDE_WINDOWS = { five_hour: 300, seven_day: 10080 };

/** Lignes JSON lisibles ; une ligne coupée ou étrangère est ignorée. */
const jsonLines = (text) => String(text ?? '').split('\n').flatMap((line) => {
  try { return line.trim().startsWith('{') ? [JSON.parse(line)] : []; } catch { return []; }
});

const percent = (n) => Math.max(0, Math.min(100, Math.round(n)));
const fenetre = (minutes, utilise, reset) => ({ minutes, utilise: percent(utilise), reset: reset ?? null });
const withTokens = (tokens) => (Number.isFinite(tokens) && tokens > 0 ? { tokens } : {});

/** Sortie de `claude -p --output-format stream-json --verbose`. */
export function fromClaudeStream(text, now = new Date().toISOString()) {
  const events = jsonLines(text);
  const result = events.findLast((e) => e.type === 'result');
  const windows = events.findLast((e) => e.type === 'rate_limit_event' && e.rate_limit_info?.unifiedWindows)?.rate_limit_info.unifiedWindows ?? {};
  const fenetres = Object.entries(CLAUDE_WINDOWS)
    .filter(([key]) => Number.isFinite(windows[key]?.utilization))
    .map(([key, minutes]) => fenetre(minutes, windows[key].utilization * 100, windows[key].resetsAt));
  const u = result?.usage ?? {};
  const tokens = (u.input_tokens ?? 0) + (u.cache_creation_input_tokens ?? 0) + (u.cache_read_input_tokens ?? 0) + (u.output_tokens ?? 0);
  return { usage: { moteur: 'claude', releve: now, ...withTokens(tokens), fenetres }, summary: String(result?.result ?? '') };
}

/** Limites de Codex, écrites en snake_case dans le journal de session et en camelCase par l'app-server. */
export function fromCodexRateLimits(limits, now = new Date().toISOString()) {
  const fenetres = [limits?.primary, limits?.secondary].flatMap((w) => {
    const used = w?.used_percent ?? w?.usedPercent;
    const minutes = w?.window_minutes ?? w?.windowDurationMins;
    return Number.isFinite(used) && Number.isFinite(minutes) ? [fenetre(minutes, used, w.resets_at ?? w.resetsAt)] : [];
  });
  return { moteur: 'codex', releve: now, fenetres };
}

/** Journal de session de Codex ($CODEX_HOME/sessions/**\/rollout-*.jsonl). */
export function fromCodexRollout(text, now = new Date().toISOString()) {
  const counts = jsonLines(text).map((e) => e.payload).filter((p) => p?.type === 'token_count');
  const { moteur, releve, fenetres } = fromCodexRateLimits(counts.findLast((p) => p.rate_limits)?.rate_limits, now);
  return { moteur, releve, ...withTokens(counts.findLast((p) => p.info)?.info.total_token_usage?.total_tokens), fenetres };
}

/** Gemini gratuit ne publie pas son solde : on sait seulement quand il est épuisé. */
export function fromAgyOutput(text, exitCode, now = new Date().toISOString()) {
  const epuise = exitCode !== 0 && /RESOURCE_EXHAUSTED|\b429\b/.test(String(text ?? ''));
  return { moteur: 'agy', releve: now, fenetres: [], ...(epuise ? { epuise: true } : {}) };
}

/** Commentaire HTML invisible, relu par l'app dans un commentaire d'issue ou un journal. */
export function marker(usage) {
  const json = JSON.stringify(usage).replace(/</g, '\\u003c').replace(/>/g, '\\u003e');
  return `<!-- atelier-usage ${json} -->`;
}

// CLI : node lib/usage.mjs claude <flux.jsonl> <usage.json> [resume.md]
//       node lib/usage.mjs codex <rollout.jsonl> <usage.json>
//       node lib/usage.mjs agy <sortie.txt> <usage.json> <code>
//       node lib/usage.mjs marker <usage.json>…
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [kind, ...args] = process.argv.slice(2);
  const [input, output, extra] = args;
  const text = kind !== 'marker' && input && existsSync(input) ? readFileSync(input, 'utf8') : '';
  const save = (usage) => writeFileSync(output, JSON.stringify(usage));
  if (kind === 'claude') {
    const { usage, summary } = fromClaudeStream(text);
    save(usage);
    if (extra) writeFileSync(extra, summary);
  } else if (kind === 'codex') {
    save(fromCodexRollout(text));
  } else if (kind === 'agy') {
    save(fromAgyOutput(text, Number(extra)));
  } else if (kind === 'marker') {
    for (const file of args.filter((f) => existsSync(f))) console.log(marker(JSON.parse(readFileSync(file, 'utf8'))));
  } else {
    console.error('usage : node lib/usage.mjs claude|codex|agy|marker …');
    process.exit(2);
  }
}

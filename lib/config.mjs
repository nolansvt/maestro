// Fusion des réglages : défauts de l'atelier ← surcharge partielle du projet (.atelier.json).
import { readFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

import { mergeConfig } from '../app/lib/config-core.mjs';

export { mergeConfig };

const isObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

/** Lit le texte de .atelier.json ; un fichier illisible donne un avertissement, jamais une erreur. */
export function parseOverride(text) {
  if (text === null || text === undefined || text.trim() === '') return { override: null, warning: null };
  try {
    const data = JSON.parse(text);
    if (!isObject(data)) return { override: null, warning: '.atelier.json illisible : un objet JSON est attendu. Réglages par défaut utilisés.' };
    return { override: data, warning: null };
  } catch (e) {
    return { override: null, warning: `.atelier.json illisible (${e.message}). Réglages par défaut utilisés.` };
  }
}

// CLI : node lib/config.mjs <defaults.json> [projet.json]
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [defaultsPath, projectPath] = process.argv.slice(2);
  if (!defaultsPath) {
    console.error('usage : node lib/config.mjs <defaults.json> [projet.json]');
    process.exit(2);
  }
  const defaults = JSON.parse(readFileSync(defaultsPath, 'utf8'));
  const text = projectPath && existsSync(projectPath) ? readFileSync(projectPath, 'utf8') : null;
  const { override, warning } = parseOverride(text);
  if (warning) console.error(warning);
  process.stdout.write(JSON.stringify(mergeConfig(defaults, override), null, 2) + '\n');
}

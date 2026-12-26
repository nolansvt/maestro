// Prompt envoyé au moteur (Claude, Antigravity ou Codex).
import { writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const stripCommand = (comment) => String(comment ?? '').replace(/^\s*\/agent\b[:\s]*/i, '').trim();

export function buildPrompt({ title, body, comment, pr }) {
  const parts = [
    'Tu travailles sur ce dépôt pour réaliser la demande ci-dessous.',
    '',
    '## Méthode',
    '- Commence par lire AGENTS.md à la racine : il contient les conventions du projet et le Journal des interventions précédentes.',
    '- Ne lis que les fichiers nécessaires à la demande ; ne parcours pas tout le dépôt.',
    '- Fais la modification la plus simple qui répond à la demande, en respectant le style existant.',
    '- Ne fais ni commit ni push : la branche et la pull request sont créées après toi.',
    '- Avant de finir, ajoute une ligne datée dans la section « Journal » d\'AGENTS.md (ce que tu as changé, ce qu\'il faut savoir).',
    '- Écris tes messages et la description de tes commandes en français, simplement : ils sont affichés dans l\'app.',
    '- Termine par un résumé de ce que tu as fait, en français, 5 lignes maximum.',
    '',
    '## Demande',
    `### ${String(title ?? '').trim()}`,
  ];
  if (body && String(body).trim()) parts.push('', String(body).trim());
  const follow = stripCommand(comment);
  if (follow) {
    parts.push('', '## Suite demandée');
    if (pr) parts.push(`La branche contient déjà le travail de la PR #${pr} : complète-le, ne repars pas de zéro.`, '');
    parts.push(follow);
  }
  return parts.join('\n') + '\n';
}

// CLI : node router/prompt.mjs <sortie> ; lit ISSUE_TITLE, ISSUE_BODY, COMMENT_BODY, ATELIER_PR.
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const out = process.argv[2];
  if (!out) {
    console.error('usage : node router/prompt.mjs <sortie>');
    process.exit(2);
  }
  writeFileSync(out, buildPrompt({ title: process.env.ISSUE_TITLE, body: process.env.ISSUE_BODY, comment: process.env.COMMENT_BODY, pr: process.env.ATELIER_PR }));
}

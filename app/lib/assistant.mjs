// Assistant de rédaction : transforme une demande libre en issue claire, avec Gemini (clé gratuite).
export const DEFAULT_MODEL = 'gemini-flash-latest';

export class AssistantError extends Error {
  /** kind : 'quota' | 'cle' | 'reseau' */
  constructor(kind, message) {
    super(message);
    this.name = 'AssistantError';
    this.kind = kind;
  }
}

const CONSIGNES = `Tu aides à rédiger une demande de travail pour un agent de code (Claude Code ou Antigravity) sur un dépôt GitHub.
Écris en français. L'issue doit être concise et actionnable :
- un titre court à l'impératif (moins de 70 caractères) ;
- un corps en Markdown avec trois sections : « Contexte », « Attendu », « Critères de fin » (liste à puces).
N'invente pas de détails techniques que l'utilisateur n'a pas donnés ; reste fidèle à sa demande.`;

async function callGemini(prompt, { apiKey, model = DEFAULT_MODEL, fetchImpl = (...a) => fetch(...a) }) {
  let res;
  try {
    res = await fetchImpl(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey },
      body: JSON.stringify({
        contents: [{ role: 'user', parts: [{ text: prompt }] }],
        generationConfig: { responseMimeType: 'application/json', temperature: 0.3 },
      }),
    });
  } catch {
    throw new AssistantError('reseau', "Assistant injoignable : vérifie la connexion réseau.");
  }
  if (res.status === 429) throw new AssistantError('quota', "Quota gratuit de Gemini épuisé pour l'instant. Réessaie plus tard ou envoie la demande sans assistant.");
  if ([400, 401, 403].includes(res.status)) throw new AssistantError('cle', 'Clé Gemini refusée : vérifie-la dans Réglages.');
  if (!res.ok) throw new AssistantError('reseau', `Assistant indisponible (Gemini ${res.status}). Réessaie ou envoie la demande sans assistant.`);
  try {
    const data = await res.json();
    const text = data.candidates[0].content.parts.map((p) => p.text ?? '').join('');
    return JSON.parse(text);
  } catch {
    throw new AssistantError('reseau', "Réponse inattendue de l'assistant. Réessaie ou envoie la demande sans assistant.");
  }
}

const asIssue = (r) => {
  if (!r || typeof r.title !== 'string' || !r.title.trim()) throw new AssistantError('reseau', "Réponse inattendue de l'assistant. Réessaie ou envoie la demande sans assistant.");
  return { title: r.title.trim(), body: String(r.body ?? '').trim() };
};

/** Mode « Reformuler » : une proposition d'issue à valider. */
export async function reformulate(text, opts) {
  const prompt = `${CONSIGNES}

Reformule cette demande en issue. Réponds uniquement en JSON : {"title": "...", "body": "..."}.

Demande :
${text}`;
  return asIssue(await callGemini(prompt, opts));
}

/** Mode « Poser des questions » : une question à la fois, puis l'issue. */
export async function nextStep(history, { maxQuestions = 3, ...opts }) {
  const asked = history.filter((m) => m.role === 'assistant').length;
  const limitReached = asked >= maxQuestions;
  const transcript = history.map((m) => `${m.role === 'user' ? 'Utilisateur' : 'Assistant'} : ${m.text}`).join('\n');
  const regle = limitReached
    ? `Tu as déjà posé ${asked} question(s) : n'en pose plus. Rédige l'issue maintenant avec ce que tu sais.`
    : `Si une information indispensable manque, pose UNE question courte (il t'en reste ${maxQuestions - asked}). Sinon, rédige l'issue.`;
  const prompt = `${CONSIGNES}

${regle}
Réponds uniquement en JSON, soit {"type": "question", "question": "..."}, soit {"type": "issue", "title": "...", "body": "..."}.

Conversation :
${transcript}`;
  const r = await callGemini(prompt, opts);

  if (r?.type === 'question' && !limitReached && typeof r.question === 'string' && r.question.trim()) {
    return { type: 'question', question: r.question.trim() };
  }
  if (r?.type === 'question') {
    // Limite atteinte mais l'assistant insiste : on rédige l'issue à partir de la conversation.
    const first = history.find((m) => m.role === 'user')?.text ?? 'Demande';
    return { type: 'issue', title: first.split('\n')[0].slice(0, 70), body: transcript };
  }
  return { type: 'issue', ...asIssue(r) };
}

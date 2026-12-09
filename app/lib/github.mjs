// Client minimal de l'API REST GitHub pour l'app Atelier (navigateur et Node).
const API = 'https://api.github.com';

export class GitHubError extends Error {
  constructor(message, status = 0) {
    super(message);
    this.name = 'GitHubError';
    this.status = status;
  }
}

const MESSAGES = {
  401: 'Jeton GitHub refusé : vérifie-le dans Réglages.',
  403: 'Accès refusé par GitHub : droits du jeton insuffisants ou limite atteinte.',
  404: 'Introuvable sur GitHub (dépôt, fichier ou droits du jeton).',
  409: 'Conflit sur GitHub : le fichier a changé entre-temps, recharge et réessaie.',
  422: 'GitHub a refusé la demande (données invalides).',
};

/** Base64 sûr pour l'UTF-8 (accents). */
export function encodeBase64(text) {
  const bytes = new TextEncoder().encode(text);
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}
export function decodeBase64(b64) {
  const bin = atob(String(b64).replace(/\s/g, ''));
  return new TextDecoder().decode(Uint8Array.from(bin, (c) => c.charCodeAt(0)));
}

const engineOf = (labels) => (labels.includes('claude') ? 'claude' : labels.includes('agy') ? 'agy' : null);
const closes = (body, n) => new RegExp(`\\b(closes|fixes|resolves)\\s+#${n}\\b`, 'i').test(body ?? '');

export class GitHub {
  constructor(token, fetchImpl = (...a) => fetch(...a), { atelierRepo = 'maestro' } = {}) {
    this.token = token;
    this.fetch = fetchImpl;
    this.atelierRepo = atelierRepo;
  }

  async request(path, { method = 'GET', body, allow404 = false } = {}) {
    let res;
    try {
      res = await this.fetch(`${API}${path}`, {
        method,
        headers: {
          Authorization: `Bearer ${this.token}`,
          Accept: 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
          ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
        },
        ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
      });
    } catch {
      throw new GitHubError('GitHub injoignable : vérifie la connexion réseau.');
    }
    if (res.status === 404 && allow404) return null;
    if (!res.ok) throw new GitHubError(MESSAGES[res.status] ?? `Erreur GitHub (${res.status}).`, res.status);
    if (res.status === 204) return {};
    const text = await res.text();
    return text ? JSON.parse(text) : {};
  }

  /** Identifiant du propriétaire du jeton. */
  async me() {
    this.login ??= (await this.request('/user')).login;
    return this.login;
  }

  async listRepos() {
    const repos = await this.request('/user/repos?per_page=100&affiliation=owner&sort=updated');
    return Promise.all(
      repos.map(async (r) => ({
        fullName: r.full_name,
        active: (await this.request(`/repos/${r.full_name}/contents/.github/workflows/agents.yml`, { allow404: true })) !== null,
      })),
    );
  }

  /** Déclenche activer-projet.yml sur le dépôt de l'atelier du même propriétaire. */
  async activate(fullName) {
    const owner = fullName.split('/')[0];
    await this.request(`/repos/${owner}/${this.atelierRepo}/actions/workflows/activer-projet.yml/dispatches`, {
      method: 'POST',
      body: { ref: 'main', inputs: { repo: fullName } },
    });
  }

  async createIssue(fullName, { title, body, labels = [] }) {
    const issue = await this.request(`/repos/${fullName}/issues`, { method: 'POST', body: { title, body, labels } });
    return { number: issue.number, url: issue.html_url };
  }

  async comment(fullName, number, body) {
    await this.request(`/repos/${fullName}/issues/${number}/comments`, { method: 'POST', body: { body } });
  }

  /** Demandes du propriétaire seulement ; PR ouvertes depuis ce dépôt seulement (pas depuis un fork). */
  async listRequests(fullName) {
    const me = await this.me();
    const [issues, pulls] = await Promise.all([
      this.request(`/repos/${fullName}/issues?state=all&per_page=30&sort=created&direction=desc&creator=${encodeURIComponent(me)}`),
      this.request(`/repos/${fullName}/pulls?state=all&per_page=50&sort=created&direction=desc`),
    ]);
    return issues
      .filter((i) => !i.pull_request)
      .map((i) => {
        const labels = (i.labels ?? []).map((l) => (typeof l === 'string' ? l : l.name));
        const pr = pulls.find((p) => closes(p.body, i.number) && (p.state === 'open' || p.merged_at) && p.head?.repo?.full_name === fullName);
        const state = labels.includes('agent:en-cours') ? 'en-cours'
          : labels.includes('agent:echec') ? 'echec'
          : pr ? 'pr-prete'
          : 'en-attente';
        return { number: i.number, title: i.title, engine: engineOf(labels), state, prUrl: pr?.html_url ?? null };
      });
  }

  async readJson(fullName, path) {
    const file = await this.request(`/repos/${fullName}/contents/${path}`, { allow404: true });
    if (file === null) return null;
    return { data: JSON.parse(decodeBase64(file.content)), sha: file.sha };
  }

  async writeJson(fullName, path, data, sha) {
    await this.request(`/repos/${fullName}/contents/${path}`, {
      method: 'PUT',
      body: {
        message: `chore: réglages Atelier (${path})`,
        content: encodeBase64(JSON.stringify(data, null, 2) + '\n'),
        ...(sha ? { sha } : {}),
      },
    });
  }

  async deleteFile(fullName, path, sha) {
    await this.request(`/repos/${fullName}/contents/${path}`, {
      method: 'DELETE',
      body: { message: `chore: réglages Atelier par défaut (${path} supprimé)`, sha },
    });
  }
}

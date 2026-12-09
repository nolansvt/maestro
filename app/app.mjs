// Atelier — écrans de l'app (HTML/JS sans build).
import { GitHub, GitHubError } from './lib/github.mjs';
import { reformulate, nextStep, AssistantError, DEFAULT_MODEL } from './lib/assistant.mjs';
import { mergeConfig, diffConfig, parseWords } from './lib/config-core.mjs';

// ---------- Réglages de l'app (localStorage) ----------

const KEY = 'atelier.app';
const PROJET_KEY = 'atelier.projet';
const DEFAULT_SETTINGS = {
  githubToken: '',
  geminiKey: '',
  atelierRepo: 'maestro',
  assistant: { mode: 'reformuler', modele: DEFAULT_MODEL, maxQuestions: 3 },
};

function read(key) {
  try { return localStorage.getItem(key); } catch { return null; }
}
function write(key, value) {
  try {
    if (value === null) localStorage.removeItem(key);
    else localStorage.setItem(key, value);
    return true;
  } catch { return false; }
}
function loadSettings() {
  try { return mergeConfig(DEFAULT_SETTINGS, JSON.parse(read(KEY) ?? 'null')); } catch { return structuredClone(DEFAULT_SETTINGS); }
}

const ENGINES = { auto: 'Auto', agy: 'Antigravity', claude: 'Claude' };
const STATES = { 'en-attente': 'En attente', 'en-cours': 'En cours', 'pr-prete': 'PR prête', echec: 'Échec' };

const newDraft = () => ({ text: '', phase: 'ecrire', history: [], issue: { title: '', body: '' }, engine: 'auto', busy: false, error: null });

const state = {
  settings: loadSettings(),
  repo: read(PROJET_KEY),
  screen: null,
  draft: newDraft(),
  reglages: 'app',
  poll: null,
};

const gh = () => new GitHub(state.settings.githubToken, undefined, { atelierRepo: state.settings.atelierRepo });

// ---------- Petits outils DOM (textContent uniquement : aucun HTML venu de GitHub n'est interprété) ----------

function h(tag, props = {}, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(props ?? {})) {
    if (v === false || v === null || v === undefined) continue;
    if (k.startsWith('on')) el.addEventListener(k.slice(2).toLowerCase(), v);
    else if (k === 'class') el.className = v;
    else if (['value', 'checked', 'disabled', 'type', 'placeholder', 'rows', 'min', 'max', 'name', 'id', 'href', 'target', 'rel', 'autocomplete', 'required'].includes(k)) el[k] = v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  for (const c of children.flat(Infinity)) if (c !== null && c !== undefined && c !== false) el.append(c instanceof Node ? c : String(c));
  return el;
}

/** append() sans les valeurs vides (le DOM écrirait « null »). */
function add(parent, ...children) {
  parent.append(...children.flat(Infinity).filter((c) => c !== null && c !== undefined && c !== false));
}

let annonceTimer;
function annonce(message) {
  const el = document.getElementById('annonce');
  el.textContent = message;
  el.classList.add('visible');
  clearTimeout(annonceTimer);
  annonceTimer = setTimeout(() => el.classList.remove('visible'), 3500);
}

/** Encadré d'erreur : le message, puis de quoi s'en sortir. */
function erreur(err, ...actions) {
  const extra = [];
  if (err instanceof GitHubError && err.status === 401) extra.push(h('button', { type: 'button', onclick: () => go('reglages') }, 'Ouvrir les réglages'));
  if (err instanceof AssistantError && err.kind === 'cle') extra.push(h('button', { type: 'button', onclick: () => go('reglages') }, 'Ouvrir les réglages'));
  return h('div', { class: 'erreur', role: 'alert' }, h('p', {}, err?.message ?? String(err)), h('div', { class: 'actions' }, ...actions, ...extra));
}

function champ(labelText, input, note) {
  const id = `champ-${Math.random().toString(36).slice(2, 9)}`;
  input.id = id;
  return h('div', {}, h('label', { for: id }, labelText, note ? h('span', { class: 'note' }, note) : null), input);
}
function coche(labelText, input) {
  return h('label', { class: 'coche' }, input, h('span', {}, labelText));
}

// ---------- Navigation ----------

function go(screen) {
  state.screen = screen;
  clearInterval(state.poll);
  for (const b of document.querySelectorAll('[data-ecran]')) {
    if (b.dataset.ecran === screen) b.setAttribute('aria-current', 'page');
    else b.removeAttribute('aria-current');
  }
  const main = document.getElementById('ecran');
  main.replaceChildren();
  ({ projets: ecranProjets, demande: ecranDemande, suivi: ecranSuivi, reglages: ecranReglages })[screen](main);
  main.focus({ preventScroll: true });
  window.scrollTo(0, 0);
}

function renderEntete() {
  const b = document.getElementById('projet');
  b.replaceChildren(...(state.repo ? ['Projet ', h('strong', {}, state.repo)] : ['Choisir un projet']));
}

function choisirProjet(fullName) {
  state.repo = fullName;
  write(PROJET_KEY, fullName);
  renderEntete();
}

const sansJeton = (main, quoi) => add(main, 
  h('p', { class: 'aide' }, `Ajoute ton jeton GitHub dans Réglages pour ${quoi}.`),
  h('div', { class: 'actions' }, h('button', { type: 'button', class: 'principal', onclick: () => go('reglages') }, 'Ouvrir les réglages')),
);
const sansProjet = (main) => add(main, 
  h('p', { class: 'aide' }, 'Choisis d\'abord un projet activé.'),
  h('div', { class: 'actions' }, h('button', { type: 'button', class: 'principal', onclick: () => go('projets') }, 'Choisir un projet')),
);

// ---------- Projets ----------

async function ecranProjets(main) {
  add(main, h('h1', {}, 'Projets'));
  if (!state.settings.githubToken) return sansJeton(main, 'voir tes dépôts');
  add(main, h('p', { class: 'aide' }, 'Un projet activé reçoit tes demandes. L\'activation installe le workflow, les clés et les labels.'));
  const liste = h('ul', { class: 'liste', 'aria-busy': 'true' }, h('li', { class: 'attente' }, 'Chargement des dépôts…'));
  add(main, liste, h('div', { class: 'actions' }, h('button', { type: 'button', class: 'discret', onclick: () => go('projets') }, 'Actualiser')));
  try {
    const repos = await gh().listRepos();
    liste.removeAttribute('aria-busy');
    if (!repos.length) return liste.replaceChildren(h('li', { class: 'vide' }, 'Aucun dépôt trouvé pour ce jeton. Vérifie ses droits dans Réglages.'));
    liste.replaceChildren(...repos.map((r) => {
      if (r.active) {
        return h('li', {},
          h('button', { type: 'button', class: 'nom', onclick: () => { choisirProjet(r.fullName); go('demande'); } }, r.fullName),
          h('span', { class: 'pastille actif' }, state.repo === r.fullName ? 'Activé · choisi' : 'Activé'));
      }
      const activer = h('button', { type: 'button' }, 'Activer');
      activer.addEventListener('click', async () => {
        activer.disabled = true;
        activer.textContent = 'Activation…';
        try {
          await gh().activate(r.fullName);
          activer.textContent = 'Activation lancée';
          annonce(`Activation de ${r.fullName} lancée. Actualise dans une à deux minutes.`);
        } catch (e) {
          activer.disabled = false;
          activer.textContent = 'Activer';
          liste.before(erreur(e));
        }
      });
      return h('li', {}, h('span', { class: 'nom' }, r.fullName), activer);
    }));
  } catch (e) {
    liste.removeAttribute('aria-busy');
    liste.replaceChildren(h('li', {}, erreur(e, h('button', { type: 'button', onclick: () => go('projets') }, 'Réessayer'))));
  }
}

// ---------- Demande ----------

function ecranDemande(main) {
  add(main, h('h1', {}, 'Demande'));
  if (!state.settings.githubToken) return sansJeton(main, 'envoyer une demande');
  if (!state.repo) return sansProjet(main);
  const d = state.draft;
  if (d.phase === 'ecrire') return phaseEcrire(main, d);
  if (d.phase === 'questions') return phaseQuestions(main, d);
  return phaseTicket(main, d);
}

const rerender = () => go('demande');

/** Issue tirée du texte brut : première ligne en titre. */
function sansAssistant(d) {
  const text = d.text.trim();
  const [first, ...rest] = text.split('\n');
  const long = first.length > 70;
  const title = long ? `${first.slice(0, 70).replace(/\s+\S*$/, '')}…` : first;
  d.issue = { title, body: long ? text : rest.join('\n').trim() };
  d.phase = 'issue';
  d.error = null;
  rerender();
}

const assistantOpts = () => ({ apiKey: state.settings.geminiKey, model: state.settings.assistant.modele || DEFAULT_MODEL, maxQuestions: Number(state.settings.assistant.maxQuestions) || 3 });

async function lancerAssistant(d) {
  d.busy = true;
  d.error = null;
  rerender();
  try {
    if (state.settings.assistant.mode === 'questions') {
      if (!d.history.length) d.history = [{ role: 'user', text: d.text.trim() }];
      const step = await nextStep(d.history, assistantOpts());
      if (step.type === 'question') {
        d.history.push({ role: 'assistant', text: step.question });
        d.phase = 'questions';
      } else {
        d.issue = { title: step.title, body: step.body };
        d.phase = 'issue';
      }
    } else {
      d.issue = await reformulate(d.text.trim(), assistantOpts());
      d.phase = 'issue';
    }
  } catch (e) {
    d.error = e;
  }
  d.busy = false;
  rerender();
}

function boutonSansAssistant(d) {
  return h('button', { type: 'button', disabled: d.busy, onclick: () => sansAssistant(d) }, 'Rédiger sans assistant');
}

function phaseEcrire(main, d) {
  const zone = h('textarea', { rows: 8, value: d.text, placeholder: 'Par exemple : ajoute un mode sombre à la page d\'accueil' });
  zone.addEventListener('input', () => { d.text = zone.value; maj(); });
  const avecCle = Boolean(state.settings.geminiKey);
  const modeTexte = state.settings.assistant.mode === 'questions' ? 'te posera quelques questions puis rédigera l\'issue' : 'reformulera ta demande en issue';
  const lancer = h('button', { type: 'button', class: 'principal', onclick: () => lancerAssistant(d) }, d.busy ? 'Rédaction…' : 'Rédiger avec l\'assistant');
  const brut = boutonSansAssistant(d);
  function maj() {
    const vide = !d.text.trim();
    lancer.disabled = d.busy || vide || !avecCle;
    brut.disabled = d.busy || vide;
  }
  maj();
  add(main, 
    champ('Ce que tu veux', zone, `Écris librement, pour ${state.repo}.`),
    d.error ? erreur(d.error, h('button', { type: 'button', onclick: () => lancerAssistant(d) }, 'Réessayer'), boutonSansAssistant(d)) : null,
    h('div', { class: 'actions' }, avecCle ? lancer : null, brut),
    h('p', { class: 'aide' }, avecCle ? `L'assistant ${modeTexte}. Tu pourras tout modifier avant l'envoi.` : 'Ajoute une clé Gemini dans Réglages pour te faire aider à rédiger.'),
  );
}

function phaseQuestions(main, d) {
  const reponse = h('textarea', { rows: 3, placeholder: 'Ta réponse' });
  const repondre = h('button', { type: 'button', class: 'principal', disabled: d.busy }, d.busy ? 'Rédaction…' : 'Répondre');
  repondre.addEventListener('click', () => {
    if (!reponse.value.trim()) return reponse.focus();
    d.history.push({ role: 'user', text: reponse.value.trim() });
    lancerAssistant(d);
  });
  const finir = h('button', { type: 'button', disabled: d.busy }, 'Rédiger l\'issue maintenant');
  finir.addEventListener('click', async () => {
    d.busy = true;
    rerender();
    try {
      const asked = d.history.filter((m) => m.role === 'assistant').length;
      const step = await nextStep(d.history, { ...assistantOpts(), maxQuestions: asked });
      d.issue = { title: step.title, body: step.body };
      d.phase = 'issue';
      d.error = null;
    } catch (e) { d.error = e; }
    d.busy = false;
    rerender();
  });
  add(main, 
    h('ul', { class: 'conversation', 'aria-label': 'Conversation avec l\'assistant' },
      d.history.map((m) => h('li', { class: m.role }, m.text))),
    d.error ? erreur(d.error, boutonSansAssistant(d)) : null,
    champ('Ta réponse', reponse),
    h('div', { class: 'actions' }, repondre, finir,
      h('button', { type: 'button', class: 'discret', onclick: () => { state.draft = newDraft(); rerender(); } }, 'Recommencer')),
  );
}

function phaseTicket(main, d) {
  const titre = h('textarea', { class: 'titre-ticket', rows: 1, value: d.issue.title, 'aria-label': 'Titre de l\'issue', placeholder: 'Titre' });
  const ajuster = () => { titre.style.height = 'auto'; titre.style.height = `${titre.scrollHeight}px`; };
  titre.addEventListener('input', () => { titre.value = titre.value.replace(/\n/g, ' '); d.issue.title = titre.value; envoyer.disabled = !titre.value.trim(); ajuster(); });
  requestAnimationFrame(ajuster);
  const corps = h('textarea', { rows: 10, value: d.issue.body, 'aria-label': 'Description de l\'issue' });
  corps.addEventListener('input', () => { d.issue.body = corps.value; });

  const radios = Object.entries(ENGINES).map(([value, text]) => {
    const id = `moteur-${value}`;
    const input = h('input', { type: 'radio', name: 'moteur', id, value, checked: d.engine === value });
    input.addEventListener('change', () => { d.engine = value; explication.textContent = explique(value); });
    return [input, h('label', { for: id }, text)];
  });
  const explique = (v) => v === 'auto'
    ? 'Le tri choisit : design et petites tâches chez Antigravity, grosses tâches chez Claude.'
    : `${ENGINES[v]} réalisera la demande, sans tri.`;
  const explication = h('p', { class: 'aide' }, explique(d.engine));

  const envoyer = h('button', { type: 'button', class: 'principal', disabled: d.busy || !d.issue.title.trim() }, d.busy ? 'Envoi…' : 'Envoyer');
  envoyer.addEventListener('click', async () => {
    d.busy = true;
    envoyer.disabled = true;
    envoyer.textContent = 'Envoi…';
    try {
      const labels = d.engine === 'auto' ? [] : [d.engine];
      const issue = await gh().createIssue(state.repo, { title: d.issue.title.trim(), body: d.issue.body.trim(), labels });
      state.draft = newDraft();
      annonce(`Demande envoyée : #${issue.number}`);
      go('suivi');
    } catch (e) {
      d.busy = false;
      d.error = e;
      rerender();
    }
  });

  add(main, 
    h('section', { class: 'ticket', 'aria-label': 'Issue proposée' },
      h('div', { class: 'en-tete-ticket' }, h('span', {}, 'Bon de travail'), h('span', {}, state.repo)),
      h('hr', { class: 'perforation' }),
      titre,
      champ('Description', corps, 'Modifiable avant l\'envoi.'),
      h('div', { role: 'radiogroup', 'aria-label': 'Moteur', class: 'interrupteur' }, radios),
      explication,
    ),
    d.error ? erreur(d.error) : null,
    h('div', { class: 'actions' }, envoyer,
      h('button', { type: 'button', class: 'discret', onclick: () => { state.draft = newDraft(); rerender(); } }, 'Recommencer')),
  );
}

// ---------- Suivi ----------

async function ecranSuivi(main) {
  add(main, h('h1', {}, 'Suivi'));
  if (!state.settings.githubToken) return sansJeton(main, 'suivre tes demandes');
  if (!state.repo) return sansProjet(main);
  const liste = h('ul', { class: 'liste', 'aria-busy': 'true' }, h('li', { class: 'attente' }, 'Chargement des demandes…'));
  add(main, liste, h('div', { class: 'actions' }, h('button', { type: 'button', class: 'discret', onclick: () => go('suivi') }, 'Actualiser')));

  async function charger() {
    try {
      const demandes = await gh().listRequests(state.repo);
      liste.removeAttribute('aria-busy');
      if (!demandes.length) {
        liste.replaceChildren(h('li', { class: 'vide' }, 'Aucune demande pour ce projet. ', h('button', { type: 'button', onclick: () => go('demande') }, 'Écrire une demande')));
        return false;
      }
      liste.replaceChildren(...demandes.map(ligneDemande));
      return demandes.some((x) => x.state === 'en-cours' || x.state === 'en-attente');
    } catch (e) {
      liste.removeAttribute('aria-busy');
      liste.replaceChildren(h('li', {}, erreur(e, h('button', { type: 'button', onclick: () => go('suivi') }, 'Réessayer'))));
      return false;
    }
  }
  if (await charger()) {
    // Actualisation discrète tant qu'une demande avance.
    state.poll = setInterval(async () => {
      if (state.screen !== 'suivi' || document.hidden || liste.querySelector('textarea')) return;
      if (!(await charger())) clearInterval(state.poll);
    }, 20000);
  }
}

function ligneDemande(r) {
  const li = h('li', { class: 'demande' });
  const continuer = h('button', { type: 'button' }, 'Continuer');
  continuer.addEventListener('click', () => {
    continuer.hidden = true;
    const suite = h('textarea', { rows: 3, placeholder: 'Ce qu\'il reste à faire' });
    const envoyer = h('button', { type: 'button', class: 'principal' }, 'Envoyer la suite');
    envoyer.addEventListener('click', async () => {
      if (!suite.value.trim()) return suite.focus();
      envoyer.disabled = true;
      try {
        await gh().comment(state.repo, r.number, `/agent ${suite.value.trim()}`);
        annonce(`Suite envoyée sur #${r.number}`);
        go('suivi');
      } catch (e) {
        envoyer.disabled = false;
        add(li, erreur(e));
      }
    });
    add(li, champ('Suite de la demande', suite, 'Repart de la branche principale et ouvre une nouvelle PR. Ajoute #claude ou #agy pour changer de moteur.'),
      h('div', { class: 'actions' }, envoyer));
    suite.focus();
  });
  add(li, 
    h('div', { class: 'ligne' },
      h('span', { class: 'titre' }, r.title),
      h('span', { class: 'numero' }, `#${r.number}`)),
    h('div', { class: 'ligne' },
      h('span', { class: `pastille ${r.state}` }, STATES[r.state]),
      r.engine ? h('span', { class: `pastille ${r.engine}` }, ENGINES[r.engine]) : null),
    h('div', { class: 'actions' },
      r.prUrl ? h('a', { class: 'bouton', href: r.prUrl, target: '_blank', rel: 'noopener' }, 'Ouvrir la PR') : null,
      h('a', { class: 'bouton', href: `https://github.com/${state.repo}/issues/${r.number}`, target: '_blank', rel: 'noopener' }, 'Voir l\'issue'),
      r.state === 'en-cours' ? null : continuer),
  );
  return li;
}

// ---------- Réglages ----------

function ecranReglages(main) {
  add(main, h('h1', {}, 'Réglages'));
  const tabs = [['app', 'App'], ['defaut', 'Par défaut'], ['projet', 'Ce projet']];
  add(main, h('div', { class: 'sous-onglets', role: 'tablist' }, tabs.map(([id, text]) =>
    h('button', { type: 'button', role: 'tab', 'aria-selected': String(state.reglages === id), onclick: () => { state.reglages = id; go('reglages'); } }, text))));
  const panneau = h('div', { role: 'tabpanel' });
  add(main, panneau);
  if (state.reglages === 'app') return reglagesApp(panneau);
  if (!state.settings.githubToken) return sansJeton(panneau, 'modifier les réglages des moteurs');
  if (state.reglages === 'defaut') return reglagesMoteurs(panneau, null);
  if (!state.repo) return sansProjet(panneau);
  return reglagesMoteurs(panneau, state.repo);
}

function reglagesApp(panneau) {
  const s = structuredClone(state.settings);
  const jeton = h('input', { type: 'password', value: s.githubToken, autocomplete: 'off', placeholder: 'github_pat_…' });
  const cle = h('input', { type: 'password', value: s.geminiKey, autocomplete: 'off', placeholder: 'AIza…' });
  const atelier = h('input', { type: 'text', value: s.atelierRepo, autocomplete: 'off' });
  const mode = h('select', {},
    h('option', { value: 'reformuler' }, 'Reformuler ma demande'),
    h('option', { value: 'questions' }, 'Me poser des questions'));
  mode.value = s.assistant.mode;
  const modele = h('input', { type: 'text', value: s.assistant.modele, autocomplete: 'off' });
  const max = h('input', { type: 'number', min: 1, max: 10, value: s.assistant.maxQuestions });

  const enregistrer = h('button', { type: 'button', class: 'principal' }, 'Enregistrer');
  enregistrer.addEventListener('click', () => {
    const next = {
      githubToken: jeton.value.trim(),
      geminiKey: cle.value.trim(),
      atelierRepo: atelier.value.trim() || 'maestro',
      assistant: { mode: mode.value, modele: modele.value.trim() || DEFAULT_MODEL, maxQuestions: Math.min(10, Math.max(1, Number(max.value) || 3)) },
    };
    if (!write(KEY, JSON.stringify(next))) return annonce('Impossible d\'enregistrer : le stockage du navigateur est indisponible.');
    state.settings = next;
    annonce('Réglages enregistrés');
    if (!state.repo && next.githubToken) go('projets');
  });

  add(panneau, 
    h('p', { class: 'aide' }, 'Ces réglages restent sur ce téléphone.'),
    champ('Jeton GitHub', jeton, 'Le jeton du téléphone décrit dans le guide du dépôt.'),
    champ('Clé Gemini', cle, 'Gratuite sur aistudio.google.com. Sert à l\'assistant de rédaction.'),
    h('fieldset', {}, h('legend', {}, 'Assistant'),
      champ('Façon d\'aider', mode),
      champ('Modèle Gemini', modele),
      champ('Questions au maximum', max)),
    h('fieldset', {}, h('legend', {}, 'Avancé'),
      champ('Dépôt de l\'atelier', atelier, 'Le dépôt qui contient ce workflow, sans le propriétaire.')),
    h('div', { class: 'actions' }, enregistrer),
  );
}

/** Formulaire des réglages moteurs ; read() rend une config complète. */
function formulaireMoteurs(cfg) {
  const c = structuredClone(cfg);
  const moteur = h('select', {}, Object.entries({ auto: 'Auto (tri)', agy: 'Antigravity', claude: 'Claude' }).map(([v, t]) => h('option', { value: v }, t)));
  moteur.value = c.moteurParDefaut ?? 'auto';
  const seuil = h('input', { type: 'number', min: 0, value: c.tri?.seuil ?? 3 });
  const design = h('input', { type: 'checkbox', checked: Boolean(c.tri?.designVersAntigravity) });
  const mots = (list) => h('textarea', { rows: 3, value: (list ?? []).join(', ') });
  const gros = mots(c.tri?.motsGros);
  const petits = mots(c.tri?.motsPetits);
  const motsDesign = mots(c.tri?.motsDesign);
  const claudeModele = h('input', { type: 'text', value: c.claude?.modele ?? '', placeholder: 'sonnet' });
  const etapes = h('input', { type: 'number', min: 1, value: c.claude?.etapesMax ?? 15 });
  const agyModele = h('input', { type: 'text', value: c.antigravity?.modele ?? '', placeholder: 'Modèle par défaut' });
  const repli = h('input', { type: 'checkbox', checked: Boolean(c.antigravity?.repliSurClaude) });
  const branche = h('input', { type: 'text', value: c.resultat?.branche ?? '', autocomplete: 'off' });
  const num = (input, fallback) => (Number.isFinite(Number(input.value)) && input.value !== '' ? Number(input.value) : fallback);

  const node = h('div', {},
    h('fieldset', {}, h('legend', {}, 'Moteur'), champ('Moteur utilisé', moteur, 'Auto laisse le tri choisir à chaque demande.')),
    h('fieldset', {}, h('legend', {}, 'Tri automatique'),
      coche('Le design et les images partent chez Antigravity', design),
      champ('Seuil pour Claude', seuil, 'Score à atteindre : +3 par mot de grosse tâche, −2 par mot de petite tâche.'),
      champ('Mots de grosse tâche', gros, 'Séparés par des virgules.'),
      champ('Mots de petite tâche', petits),
      champ('Mots de design', motsDesign)),
    h('fieldset', {}, h('legend', {}, 'Claude'),
      champ('Modèle', claudeModele),
      champ('Étapes au maximum', etapes, 'Moins d\'étapes, moins de tokens consommés.')),
    h('fieldset', {}, h('legend', {}, 'Antigravity'),
      champ('Modèle', agyModele, 'Vide : celui d\'Antigravity.'),
      coche('Si Antigravity échoue, Claude prend le relais', repli)),
    h('fieldset', {}, h('legend', {}, 'Résultat'),
      champ('Nom des branches', branche, '{issue}, {moteur} et {run} sont remplacés.')),
  );
  const readForm = () => mergeConfig(c, {
    moteurParDefaut: moteur.value,
    tri: { seuil: num(seuil, c.tri?.seuil ?? 3), designVersAntigravity: design.checked, motsGros: parseWords(gros.value), motsPetits: parseWords(petits.value), motsDesign: parseWords(motsDesign.value) },
    claude: { modele: claudeModele.value.trim() || 'sonnet', etapesMax: num(etapes, c.claude?.etapesMax ?? 15) },
    antigravity: { modele: agyModele.value.trim(), repliSurClaude: repli.checked },
    resultat: { branche: branche.value.trim() || 'agent/{issue}-{moteur}-{run}' },
  });
  return { node, read: readForm };
}

async function reglagesMoteurs(panneau, projet) {
  const attente = h('p', { class: 'aide', 'aria-busy': 'true' }, 'Chargement des réglages…');
  add(panneau, attente);
  try {
    const github = gh();
    const owner = await github.me();
    const atelier = `${owner}/${state.settings.atelierRepo}`;
    const defauts = await github.readJson(atelier, 'atelier.config.json');
    if (!defauts) throw new GitHubError(`atelier.config.json introuvable dans ${atelier}. Vérifie le dépôt de l'atelier dans Réglages › App.`, 404);
    const surcharge = projet ? await github.readJson(projet, '.atelier.json') : null;
    const effectif = projet ? mergeConfig(defauts.data, surcharge?.data) : defauts.data;
    const form = formulaireMoteurs(effectif);
    const enregistrer = h('button', { type: 'button', class: 'principal' }, 'Enregistrer');
    const actions = h('div', { class: 'actions' }, enregistrer);

    enregistrer.addEventListener('click', async () => {
      enregistrer.disabled = true;
      try {
        if (!projet) {
          await github.writeJson(atelier, 'atelier.config.json', form.read(), defauts.sha);
          annonce('Réglages par défaut enregistrés');
        } else {
          const diff = diffConfig(defauts.data, form.read());
          if (Object.keys(diff).length) {
            await github.writeJson(projet, '.atelier.json', diff, surcharge?.sha);
            annonce('Réglages du projet enregistrés');
          } else if (surcharge) {
            await github.deleteFile(projet, '.atelier.json', surcharge.sha);
            annonce('Le projet suit les réglages par défaut');
          } else {
            annonce('Rien à enregistrer : identique aux réglages par défaut');
          }
        }
        go('reglages');
      } catch (e) {
        enregistrer.disabled = false;
        actions.before(erreur(e));
      }
    });

    if (projet && surcharge) {
      const revenir = h('button', { type: 'button' }, 'Revenir aux défauts');
      revenir.addEventListener('click', async () => {
        revenir.disabled = true;
        try {
          await github.deleteFile(projet, '.atelier.json', surcharge.sha);
          annonce('Le projet suit les réglages par défaut');
          go('reglages');
        } catch (e) {
          revenir.disabled = false;
          actions.before(erreur(e));
        }
      });
      add(actions, revenir);
    }

    attente.replaceWith(
      h('p', { class: 'aide' }, projet
        ? (surcharge
          ? `${projet} a ses propres réglages. Seules les valeurs différentes des défauts sont gardées dans .atelier.json.`
          : `${projet} suit les réglages par défaut. Une modification ici ne vaudra que pour ce projet.`)
        : `Valables pour tous les projets, sauf ceux qui ont leurs propres réglages. Enregistrés dans ${atelier}.`),
      form.node,
      actions,
    );
  } catch (e) {
    attente.replaceWith(erreur(e, h('button', { type: 'button', onclick: () => go('reglages') }, 'Réessayer')));
  }
}

// ---------- Démarrage ----------

for (const b of document.querySelectorAll('[data-ecran]')) b.addEventListener('click', () => go(b.dataset.ecran));
document.getElementById('projet').addEventListener('click', () => go('projets'));
renderEntete();
go(!state.settings.githubToken ? 'reglages' : state.repo ? 'demande' : 'projets');

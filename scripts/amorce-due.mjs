import { appendFileSync, readFileSync } from 'node:fs';

const DAY_MAP = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 };

/**
 * Calcule l'heure d'amorce (en minutes depuis minuit) située 5 h avant l'heure de pointe.
 * @param {string} heurePointe - format "HH:mm"
 * @returns {number|null}
 */
export function computeStartMinutes(heurePointe) {
  if (typeof heurePointe !== 'string') return null;
  const m = /^(\d{1,2}):(\d{2})$/.exec(heurePointe.trim());
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  if (h < 0 || h > 23 || min < 0 || min > 59) return null;
  return ((h * 60 + min - 5 * 60) % 1440 + 1440) % 1440;
}

/**
 * Indique si l'amorce doit se déclencher maintenant (fenêtre de 30 min à partir de heurePointe - 5 h).
 */
export function isAmorceDue(config, now = new Date()) {
  const a = config?.amorce;
  if (!a || !a.active) return { due: false, reason: 'Amorce désactivée' };

  const startMin = computeStartMinutes(a.heurePointe);
  if (startMin === null) return { due: false, reason: 'Heure de pointe invalide' };

  const tz = typeof a.fuseau === 'string' && a.fuseau ? a.fuseau : 'Europe/Paris';
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: tz,
    weekday: 'short',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).formatToParts(now);

  const weekdayStr = parts.find((p) => p.type === 'weekday')?.value;
  const day = DAY_MAP[weekdayStr] ?? 0;
  const hour = Number(parts.find((p) => p.type === 'hour')?.value ?? 0) % 24;
  const minute = Number(parts.find((p) => p.type === 'minute')?.value ?? 0);
  const nowMin = hour * 60 + minute;

  const jours = Array.isArray(a.jours) ? a.jours : [1, 2, 3, 4, 5];
  if (!jours.includes(day)) {
    return { due: false, reason: `Jour ${day} hors planning` };
  }

  const delta = (nowMin - startMin + 1440) % 1440;
  const due = delta >= 0 && delta < 30;
  const hh = String(Math.floor(startMin / 60)).padStart(2, '0');
  const mm = String(startMin % 60).padStart(2, '0');
  return {
    due,
    reason: due
      ? `Amorce due (${hh}:${mm} pour pointe à ${a.heurePointe}, ${tz})`
      : `Hors créneau (maintenant ${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}, amorce à ${hh}:${mm})`,
  };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const file = process.argv[2] || 'atelier.config.json';
  const config = JSON.parse(readFileSync(file, 'utf8'));
  const res = isAmorceDue(config, new Date());
  if (process.env.GITHUB_OUTPUT) {
    appendFileSync(process.env.GITHUB_OUTPUT, `due=${res.due}\nreason=${res.reason}\n`);
  } else {
    console.log(JSON.stringify(res));
  }
}

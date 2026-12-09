// Fusion et différence des réglages : partagé entre l'app (navigateur) et lib/config.mjs (Actions).
const isObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

/** Objets fusionnés récursivement ; tableaux et valeurs simples remplacés par ceux du projet. */
export function mergeConfig(defaults, override) {
  const out = structuredClone(defaults);
  if (!isObject(override)) return out;
  for (const [key, value] of Object.entries(override)) {
    out[key] = isObject(value) && isObject(out[key]) ? mergeConfig(out[key], value) : structuredClone(value);
  }
  return out;
}

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

/** Ce qui, dans `effective`, diffère de `defaults` : la surcharge partielle à enregistrer. */
export function diffConfig(defaults, effective) {
  const out = {};
  for (const [key, value] of Object.entries(effective ?? {})) {
    const base = defaults?.[key];
    if (isObject(value) && isObject(base)) {
      const sub = diffConfig(base, value);
      if (Object.keys(sub).length) out[key] = sub;
    } else if (!same(value, base)) {
      out[key] = structuredClone(value);
    }
  }
  return out;
}

/** « a, b\nc » → ['a', 'b', 'c'] */
export const parseWords = (text) => String(text ?? '').split(/[,\n]/).map((w) => w.trim()).filter(Boolean);

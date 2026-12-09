// Outils de test : faux fetch basés sur de vraies Response.
const respond = (status, body) =>
  new Response(status === 204 || body === undefined ? null : JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });

/** Répond toujours la même chose. */
export const fake = (status, body = {}) => async () => respond(status, body);

/** Répond la même chose et garde les appels ({ url, init }). */
export function spy(status, body = {}) {
  const f = async (url, init = {}) => { f.calls.push({ url: String(url), init }); return respond(status, body); };
  f.calls = [];
  return f;
}

/** Répond selon le chemin : routes = [[RegExp, status, body], …] ; sinon 404. */
export function router(routes) {
  const f = async (url, init = {}) => {
    f.calls.push({ url: String(url), init });
    const path = new URL(url).pathname;
    for (const [re, status, body] of routes) if (re.test(path)) return respond(status, body);
    return respond(404, { message: 'Not Found' });
  };
  f.calls = [];
  return f;
}

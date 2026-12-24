// Elements of a page by their class or attributes, in Node and in a browser
// alike. Attributes are read one by one: a pattern of the whole tag stopped
// finding every section of a site the day it added one more attribute.

const VOID = new Set(['br', 'img', 'input', 'meta', 'link', 'hr', 'source', 'wbr']);

export const attributes = text => Object.fromEntries([...String(text).matchAll(/([a-z_:][\w:.-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/gi)]
  .map(m => [m[1].toLowerCase(), m[2] ?? m[3] ?? m[4] ?? '']));

/** Every element that `test({tag, attributes, classes})` accepts → {tag, attributes, classes, inner, end}. */
export function elements(html, test, from = 0) {
  const out = [], tags = /<([a-z][a-z0-9]*)\b((?:"[^"]*"|'[^']*'|[^'">])*)>/gi;
  tags.lastIndex = from;
  for (let m; (m = tags.exec(html));) {
    const tag = m[1].toLowerCase(), found = attributes(m[2]);
    const element = { tag, attributes: found, classes: new Set((found.class ?? '').split(/\s+/).filter(Boolean)), start: m.index };
    if (!test(element)) continue;
    const start = m.index + m[0].length;
    if (VOID.has(tag)) { out.push({ ...element, inner: '', end: start }); continue; }
    const same = new RegExp(`<(/?)${tag}\\b[^>]*>`, 'gi');
    same.lastIndex = start;
    let depth = 1, end = html.length;
    for (let s; depth && (s = same.exec(html));) { depth += s[1] ? -1 : 1; if (!depth) end = s.index; }
    out.push({ ...element, inner: html.slice(start, end), end });
  }
  return out;
}

export const byClass = (html, name, from) => elements(html, e => e.classes.has(name), from);

/** Without scripts, styles and comments: a script may hold the markup of a page that is still being put together. */
export const withoutCode = html => html.replace(/<!--[\s\S]*?-->|<(script|style)\b(?![^>]*(?:json|song-data))[^>]*>[\s\S]*?<\/\1\s*>/gi, '');

/** The data a page carries for search engines, by its @type. */
export function linkedData(html) {
  const out = {};
  for (const m of html.matchAll(/<script[^>]*type="application\/ld\+json"[^>]*>([\s\S]*?)<\/script>/gi)) {
    try { for (const item of [JSON.parse(m[1])].flat()) out[item['@type']] ??= item; } catch { /* not ours to repair */ }
  }
  return out;
}

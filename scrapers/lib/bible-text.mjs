// One verse as ebiblia.ro has it → runs, text, and where its notes stand. The
// text is always what the runs say: made apart, the two drifted.

import { entities } from './text.mjs';

const SILENT = new Set(['script', 'sup']);
const SILENT_CLASS = /\b(?:xSym|fSym|x|f|cmp[123]|tp|noCopy)\b/;
/**
 * Signs an edition prints beside its words: "✱" and "←" for a word of the
 * original that has none of its own in the translation, "✡" at a verse. Read
 * aloud or projected they are nothing.
 */
const SIGNS = /[✱✡⬩←→●○◊★☆]+/gu;
const NO_SPACE_AFTER = /[(\[{«„“‘¿¡\s]$/u;
const NO_SPACE_BEFORE = /^[,.;·:!?)\]}”’\u05c3\u05be]/u;

/** "7225" → "H7225": a bare number is Hebrew in the Old Testament and Greek after it. */
const strongs = (value, book) => value.trim().split(/[\s,]+/).filter(Boolean).map(n => (/^\d/.test(n) ? (book <= 39 ? 'H' : 'G') + n : n.toUpperCase())).join(' ');

/** `{text, runs, gloss, hasStrong, hasWoc, isRich, notes, references, untranslated}`; notes and references are places in the text. */
export function verse(html, { book = 1, keepsSpaces = false } = {}) {
  const runs = [], open = [], marks = [], glosses = [], untranslated = [];
  let silent = 0, woc = 0, added = 0, capture = null, word = null, letters = 0;

  const say = (text, extra = {}) => {
    const kind = extra.kind ?? (woc ? 'woc' : added ? 'add' : 'plain');
    const last = runs.at(-1);
    if (last && last.kind === kind && !last.strong && !extra.strong && !extra.isWord && !last.isWord) last.text += text;
    else runs.push({ text, kind, ...extra });
    letters += text.replace(/\s/g, '').length;
  };
  const number = value => {
    // It belongs to the word before it; a second one belongs to the same word.
    const last = runs.findLast(run => run.text.trim());
    if (!last) return;
    if (last.strong) { if (!last.strong.split(' ').includes(value)) last.strong += ` ${value}`; return; }
    const m = last.text.match(/^(.*?)(\S+\s*)$/s), at = runs.indexOf(last);
    if (m[1]) runs.splice(at, 1, { ...last, text: m[1] }, { ...last, text: m[2], strong: value });
    else last.strong = value;
  };

  // A word of an interlinear: what is printed, its number and form in the
  // original, and what it means. `before` and `after`: "(" and ",".
  const finish = () => {
    const { wd = '', sr, mf: morph, before: lead = '', after: tail = '' } = word, gloss = word.ro || word.en || '', bare = wd.replace(SIGNS, '').trim();
    word = null;
    const text = bare && lead + bare + tail, last = runs.at(-1);
    if (!text && !gloss) { if (wd && sr) untranslated.push({ letters, strong: strongs(sr, book), ...(morph && { morph }) }); if (lead + tail) say(lead + tail); return; }
    // "was the father" "of ←": more of what the word before it means.
    const spoken = runs.findLast(run => run.text.trim());
    if (!text && spoken?.isWord && spoken.gloss) spoken.gloss += ` ${gloss}`;
    else {
      const space = last?.text && text && !NO_SPACE_AFTER.test(last.text) && !NO_SPACE_BEFORE.test(text) ? ' ' : '';
      say(space + text, { isWord: true, ...(sr && { strong: strongs(sr, book) }), ...(morph && { morph }), ...(gloss && { gloss }) });
    }
    if (gloss) glosses.push(gloss);
  };

  for (const m of String(html ?? '').matchAll(/<(\/?)([a-z][a-z0-9]*)\b([^>]*)>|([^<]+|<)/gi)) {
    const [, slash, tag, attributes, words] = m;
    if (words !== undefined) {
      if (silent) continue;
      if (capture) { capture.text += entities(words); continue; }
      if (word) {
        // Between its parts: "(" before it, or its meaning without the tag for it.
        const loose = entities(words).replace(SIGNS, '').trim();
        if (/\p{L}/u.test(loose)) word.loose = [word.loose, loose].filter(Boolean).join(' ');
        else if (loose) word[word.wd ? 'after' : 'before'] = (word[word.wd ? 'after' : 'before'] ?? '') + loose;
        continue;
      }
      for (const piece of entities(words).split(/([*%^])/)) {
        if (/^[*%^]$/.test(piece)) marks.push({ isReference: piece === '*', letters });
        else if (piece.replace(SIGNS, '')) say(piece.replace(SIGNS, ''));
      }
      continue;
    }
    const name = tag.toLowerCase();
    if (name === 'br' || name === 'p') { if (!slash || name === 'br') say('\n'); continue; }
    if (!slash) {
      const isSilent = SILENT.has(name) || SILENT_CLASS.test(attributes.match(/class=['"]?([^'">]*)/i)?.[1] ?? '');
      const entry = { name, isSilent, isWoc: name === 'span' && /isus/i.test(attributes), isAdded: name === 'em' || name === 'i' };
      if (/\/\s*$/.test(attributes)) continue;
      open.push(entry);
      if (isSilent) silent += 1;
      else if (silent) continue;
      else if (entry.isWoc) woc += 1;
      else if (['wd', 'sr', 'mf', 'ro', 'en'].includes(name)) {
        // Two words in one <i>.
        if (name === 'wd' && word?.wd) { word.en ??= word.loose; finish(); word = {}; }
        capture = { name, text: '' };
      }
      else if (entry.isAdded) {
        // <i> around <wd>, <ro>… is one word of an interlinear, elsewhere italics.
        if (/^[^<\p{L}]*<(?:wd|sr|mf|ro|en)\b/iu.test(html.slice(m.index + m[0].length))) {
          // The end of the word before it is not there.
          if (word?.wd) finish();
          word = {};
          entry.isWord = true;
        } else added += 1;
      }
      continue;
    }
    const at = open.findLastIndex(entry => entry.name === name);
    if (at < 0) continue;
    const [entry] = open.splice(at, 1);
    if (entry.isSilent) { silent -= 1; continue; }
    if (silent) continue;
    if (entry.isWoc) woc -= 1;
    if (capture?.name === name) {
      const text = capture.text.replace(/\s+/g, ' ').trim();
      capture = null;
      // "poarta": the numbers of the article and of the noun.
      if (word && ['sr', 'mf'].includes(name) && word[name] && text && !word.loose) word[name] += ` ${text}`;
      else if (word) word[name] ??= text;
      else if (name === 'sr') { if (text) number(strongs(text, book)); }
      else if (text.replace(SIGNS, '').trim()) say(text.replace(SIGNS, ''));
    }
    if (entry.isWord) {
      if (word) { if (word.wd && word.loose) word.en ??= word.loose; finish(); }
    } else if (entry.isAdded) added -= 1;
  }

  const tidy = tidied(runs, keepsSpaces);
  const text = tidy.map(run => run.text).join('');
  const place = count => { let i = 0; for (let n = 0; i < text.length && n < count; i++) if (!/\s/.test(text[i])) n += 1; return i; };
  const hasStrong = tidy.some(run => run.strong), hasWoc = tidy.some(run => run.kind === 'woc');
  return {
    text, gloss: glosses.join(' ').replace(/\s+([,.;:!?])/g, '$1'), hasStrong, hasWoc,
    isRich: hasStrong || hasWoc || tidy.some(run => run.kind || run.gloss), runs: tidy,
    untranslated: untranslated.map(({ letters, ...rest }) => ({ at: place(letters), ...rest })),
    notes: marks.filter(m => !m.isReference).map(m => place(m.letters)), references: marks.filter(m => m.isReference).map(m => place(m.letters)),
  };
}

/** One space between words, none at the ends or before a comma, across the edges of runs. */
function tidied(runs, keepsSpaces) {
  const out = [];
  let before = '\n';                                        // the character already written
  runs.forEach((run, i) => {
    let text = '';
    const all = run.text.replace(/[^\S\n]+/g, ' '), after = runs.slice(i + 1).map(r => r.text).join('').replace(/[^\S\n]+/g, ' ');
    for (let k = 0; k < all.length; k++) {
      const c = all[k], isSpace = c === ' ' || c === '\n';
      const rest = isSpace ? (all.slice(k + 1) + after).replace(/^ +/, '') : '', next = rest.trimStart();
      if (c === '\n') { if (before !== '\n' && next) { text = text.replace(/ $/, ''); text += '\n'; before = '\n'; } continue; }
      if (c === ' ') {
        if (/\s/.test(before) || !next || rest[0] === '\n') continue;
        // » closes a quotation, and opens one in German: "sagte: »Von".
        if (!keepsSpaces && (/^[,.;:!?”]/.test(next) || /^»(?:[\s,.;:!?]|$)/.test(next)) && !/^\.\.\./.test(next)) continue;
      }
      text += c;
      before = c;
    }
    if (text) out.push({ ...run, text });
  });
  return out.reduce((all, { text, kind, strong, morph, gloss, isWord }) => {
    const last = all.at(-1);
    if (last && !text.trim()) { last.text += text; return all; }
    if (last && last.kind === (kind === 'plain' ? undefined : kind) && !strong && !last.strong && !isWord && !last.isWord) last.text += text;
    else all.push({ text, ...(kind !== 'plain' && { kind }), ...(strong && { strong }), ...(morph && { morph }), ...(gloss && { gloss }), ...(isWord && { isWord }) });
    return all;
  }, []).map(({ isWord, ...run }) => run);
}

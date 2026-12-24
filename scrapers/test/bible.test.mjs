// Verses of ebiblia.ro. Invented words in its notation.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { verse } from '../lib/bible-text.mjs';

const word = (text, sr, mf = '') => `<i><wd>${text}</wd><sr>${sr}</sr><mf>${mf}</mf></i>`;

test('a word of the original without one in the translation is not in the text', () => {
  const read = verse(`${word('Omul', 'G1')} a ${word('văzut', 'G2')} ${word('✱', 'G3588', 'T-ASM')} pe ${word('fratele', 'G3')}; ${word('✱', 'G3588')}`, { book: 40 });
  assert.equal(read.text, 'Omul a văzut pe fratele;');
  assert.deepEqual(read.untranslated, [{ at: 12, strong: 'G3588', morph: 'T-ASM' }, { at: 24, strong: 'G3588' }]);
  assert.equal(read.text, read.runs.map(run => run.text).join(''));
});

test('a sign beside a verse', () => {
  assert.equal(verse('✡ Un rând nou,<br>și altul ←').text, 'Un rând nou,\nși altul');
});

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

test('an interlinear whose markup is broken', () => {
  const said = html => verse(html, { book: 40 }).runs.filter(run => run.text.trim()).map(run => [run.text.trim(), run.strong ?? '', run.gloss ?? '']);
  // The end of a word is not there; a bracket before one; an article and its noun in one.
  assert.deepEqual(said('<i><wd>dar</wd><sr>G1</sr><mf>CONJ</mf><i><wd>poarta</wd><sr>G2</sr><mf>T</mf><sr>G3</sr><mf>N</mf></i> <i>(<wd>care</wd><sr>G4</sr></i>'),
    [['dar', 'G1', ''], ['poarta', 'G2 G3', ''], ['(care', 'G4', '']]);
  // Two words in one, the first with its meaning beside the tag for it.
  assert.deepEqual(said('<i><wd>unu</wd> <sr>1</sr>one, <sr>5</sr><wd>doi</wd> <sr>2</sr><en>two</en></i>'), [['unu', 'G1', 'one,'], ['doi', 'G2', 'two']]);
  // "←": it belongs to the word before.
  assert.deepEqual(said('<i><ro>was the father</ro><wd>x</wd><sr>1</sr></i> <i><ro>of</ro><wd>←</wd></i> <i><ro>&nbsp;</ro><wd>y</wd><sr>2</sr></i>'), [['x', 'G1', 'was the father of'], ['y', 'G2', '']]);
});

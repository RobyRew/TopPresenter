// Letters of old code pages, and what must stay as it is.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { isRomanian, letters, plain, romanian } from '../lib/text.mjs';

test('ș and ț in any language, a mark with its letter, and nothing that cannot be seen', () => {
  assert.equal(letters('şi ţara ŞI ŢARA'), 'și țara ȘI ȚARA');
  assert.equal(letters('s\u0327i t\u0326ara a\u0306'), 'și țara ă');
  assert.equal(letters('de\u00adspre\u200b Ti\u2011am /: \u2215'), 'despre Ti-am /: /');
  assert.equal(letters('spune: \u02bdÎn Domnul ne încredem\u02bc'), "spune: 'În Domnul ne încredem'");
  assert.equal(plain('<b>Toţi</b>&nbsp;sfin&#355;ii'), 'Toți sfinții');
});

test('UTF-8 that was read as another code page', () => {
  assert.equal(letters('â€œRege-al meuâ€\u009d'), '“Rege-al meu”');
  assert.equal(letters('Rege-al \u0093meu\u0094'), 'Rege-al “meu”');
  assert.equal(letters('Â©1994 heartâ€™s heartÃ¢â‚¬â„¢s Ă‚Â©1994'), '©1994 heart’s heart’s ©1994');
  assert.equal(letters('ÎnÈ›eleg È™i cânt âÎ„…”'), 'Înțeleg și cânt âÎ„…”');
  for (const same of ['când vântul', 'Â, â, Ă', '„Âmin”', 'señor à la fête', '«Î»', 'pâ…”']) assert.equal(letters(same), same);
});

test('letters that stand for Romanian ones', () => {
  assert.equal(romanian('Cãci mã rog, ºi paºi, fraþi, ǎsta, ȋn, ĩnceput, sắ-mi, Pāmântu, `nalte'), 'Căci mă rog, și pași, frați, ăsta, în, început, să-mi, Pământu, \'nalte');
  assert.equal(romanian('milä urmeazà så sfånt blând‚ și altădať pocăinťă'), 'milă urmează să sfânt blând, și altădat\' pocăință');
  assert.equal(romanian('3ª estrofa, 1º'), '3ª estrofa, 1º');
  assert.equal(romanian('vom lua masa de Paște?î”, ho?îlor'), 'vom lua masa de Paște?î”, hoțîlor');
  // The Bible of 1921 writes the stressed a with it.
  assert.equal(romanian('Și pământul erà netocmit; însă aveà så vie', '', true), 'Și pământul erà netocmit; însă aveà să vie');
});

test('the letters of another language stay', () => {
  const portuguese = 'Não há Deus como tu, o meu coração é teu e a minha vida também', german = 'Träume und Lieder, ich will dich preisen, der du mein Gott bist und nicht fern';
  assert.equal(romanian(portuguese), portuguese);
  assert.equal(romanian(german), german);
  assert.equal(romanian('São', portuguese), 'São', 'a title is of the language of its song');
  assert.ok(isRomanian('mã rog þie Doamne, cãci tu esti Dumnezeul meu si nu ma lasi'));
  assert.ok(!isRomanian(german));
});

test('a link under a song, and a line break of a word processor', async () => {
  const { credits, textLines } = await import('../lib/song-text.mjs');
  const { lines, about } = credits(textLines('Un rând\vAlt rând\nL: https: /youtu. be/P_47 \nAudio la https://www. youtube. com/watch? v=a-b'));
  assert.deepEqual(lines.map(l => l.text), ['Un rând', 'Alt rând']);
  assert.deepEqual(about, ['https://youtu.be/P_47', 'Audio la https://www.youtube.com/watch?v=a-b']);
});

test('a character that was lost, and § for Ș', () => {
  assert.equal(letters('beau\ufffd Dar «da!\ufffd»'), 'beau… Dar «da!…»');
  assert.equal(letters('via\ufffda'), 'via\ufffda', 'which letter it was is not known');
  assert.equal(romanian('§i’n timp; § 4'), 'Și’n timp; § 4');
});

test('º is a letter in a word, and not beside a number', () => {
  assert.equal(romanian('Paºii noºtri; ºi oraº, 1º, nº 5, nº. 7, 3ª', ''), 'Pașii noștri; și oraș, 1º, nº 5, nº. 7, 3ª');
});

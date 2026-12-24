// The panel for a site that is read by people only (visits.mjs): it saves the
// songs a person opens, marks in a list those that are not in the folder yet,
// and has a button for the next of them. Every page is opened by a click.

import { download, PickedFolder } from './disk.mjs';
import { inLanguage, make, STYLE } from './look.mjs';
import { Visits } from './visits.mjs';

const TEXTS = {
  en: {
    open: 'TopPresenter', this: 'Save this song', auto: 'Save every song I open', folder: 'Choose the folder…', change: 'Another folder…', have: 'Show which songs I have…', next: 'Next new song', close: 'Close',
    allow: 'Go on saving', saved: 'Saved', changed: 'Saved again, it has changed', same: 'Already in the folder', none: 'There is no song on this page.', reading: 'Reading the folder…', isNew: 'new',
    less: 'The file in the folder has more of this song than the page shows. It was kept. Are you signed in?', sure: 'The page shows less of this song than the file in the folder has. Save it over the file all the same?',
    knows: n => `${n} songs in the folder`, waiting: n => `${n} new ones waiting`, here: n => `${n} new on this page`,
    how: 'Open the songs you want: each one is saved as you open it. The script opens no page by itself, for the site turns programs away.',
    where: 'Choose the folder with the songs of this site, or an empty one.', gone: 'The browser wants to be asked again before it writes to the folder.',
  },
  ro: {
    open: 'TopPresenter', this: 'Salvează cântarea', auto: 'Salvează fiecare cântare pe care o deschid', folder: 'Alege dosarul…', change: 'Alt dosar…', have: 'Arată ce cântări am deja…', next: 'Următoarea cântare nouă', close: 'Închide',
    allow: 'Continuă salvarea', saved: 'Salvată', changed: 'Salvată din nou, s-a schimbat', same: 'Este deja în dosar', none: 'Pe pagina aceasta nu e nicio cântare.', reading: 'Citesc dosarul…', isNew: 'nouă',
    less: 'Fișierul din dosar are mai mult din cântare decât arată pagina. A rămas neschimbat. Ești autentificat?', sure: 'Pagina arată mai puțin din cântare decât are fișierul din dosar. O salvez totuși peste el?',
    knows: n => `${n} cântări în dosar`, waiting: n => `${n} noi la rând`, here: n => `${n} noi pe pagină`,
    how: 'Deschide cântările dorite: fiecare se salvează când o deschizi. Scriptul nu deschide singur nicio pagină, fiindcă site-ul respinge programele.',
    where: 'Alege dosarul cu cântările acestui site sau unul gol.', gone: 'Browserul vrea acordul tău înainte să scrie din nou în dosar.',
  },
};
const MARK = 'data-toppresenter';
const MARKS = text => `a[${MARK}=new]::after { content: "${text.isNew}"; margin-inline-start: .5em; padding: 0 .45em; border-radius: 1em; background: #0062cc; color: #fff; font: 600 11px/1.6 system-ui, sans-serif; }
a[${MARK}=here]::after { content: "✓"; margin-inline-start: .4em; color: #2a8a3e; font: 600 12px/1 system-ui, sans-serif; }`;

/** A file each, for a browser that does not let a page write into a folder. */
const downloads = {
  async *files() {},
  async write(path, data) { download([data], path.split('/').pop(), 'application/json'); },
  async move() {},
};

export async function start(site) {
  const text = inLanguage(TEXTS), canPick = typeof window.showDirectoryPicker === 'function';
  const visits = await new Visits(site, { disk: folder => (folder ? new PickedFolder(folder) : downloads) }).open();
  // On from the start where there is a folder: a download for every page is not what anyone expects.
  const setting = 'toppresenter.auto', isAuto = () => (localStorage.getItem(setting) ?? (canPick ? 'yes' : 'no')) === 'yes';

  const host = make('div'), root = host.attachShadow({ mode: 'closed' });
  const say = make('p', { role: 'status' }), about = make('p'), count = make('p');
  const one = make('button', { className: 'main', textContent: text.this }), next = make('button', { textContent: text.next });
  const allow = make('button', { className: 'main', textContent: text.allow, hidden: true }), folder = make('button');
  const auto = make('input', { type: 'checkbox', checked: isAuto() }), close = make('button', { textContent: text.close });
  const files = make('input', { type: 'file', multiple: true, webkitdirectory: true, hidden: true });
  const opener = make('button', { className: 'open main', textContent: text.open });
  const panel = make('section', { hidden: true, ariaLabel: 'TopPresenter' }, make('header', {}, make('b', { textContent: `${site.name} → TopPresenter` }), close),
    about, one, make('label', {}, auto, text.auto), allow, next, folder, files, count, say);

  const here = () => site.at(new URL(location.href));
  const songLinks = () => [...document.querySelectorAll('a[href]')].filter(link => link.href.startsWith(location.origin));
  let marked = 0, saved = '';

  function show() {
    one.hidden = !here();
    folder.textContent = !canPick ? text.have : visits.folder ? text.change : text.folder;
    about.textContent = canPick && !visits.folder ? text.where : text.how;
    next.hidden = !visits.next.length;
    count.textContent = [visits.known.size ? text.knows(visits.known.size) : '', marked ? text.here(marked) : '', visits.next.length ? text.waiting(visits.next.length) : ''].filter(Boolean).join(' · ');
    opener.textContent = [saved ? `✓ ${saved}` : text.open, marked ? text.here(marked) : ''].filter(Boolean).join(' · ');
  }
  async function guarded(button, work) {
    button.disabled = true;
    try { await work(); } catch (error) { if (error.name !== 'AbortError') { say.textContent = error.message; open(); } } finally { button.disabled = false; show(); }
  }
  function open() { panel.hidden = false; opener.hidden = true; }

  async function save(item, isAsked) {
    if (!isAsked && canPick && !visits.folder) return false;
    if (!(await visits.isReady())) {
      if (!isAsked) { allow.hidden = false; say.textContent = text.gone; open(); return true; }
      if (!(await visits.allow())) return true;
      allow.hidden = true;
    }
    const html = document.documentElement.outerHTML, read = isAsked ? visits.read(item, html) : visits.settled(item, html);
    if (!read) { if (isAsked) say.textContent = text.none; return false; }
    let result = await visits.save(item, read);
    if (result.state === 'less' && isAsked && window.confirm(text.sure)) result = await visits.save(item, read, { isSure: true });
    if (result.state === 'less') { say.textContent = text.less; open(); return true; }
    say.textContent = `${{ written: text.saved, updated: text.changed, same: text.same }[result.state]}: ${result.title}`;
    saved = result.title;
    await mark();
    return true;
  }

  one.onclick = () => guarded(one, async () => {
    if (canPick && !visits.folder) await choose();
    const item = here();
    if (item) await save(item, true);
  });
  allow.onclick = () => guarded(allow, async () => { const item = here(); if (item) await save(item, true); else allow.hidden = await visits.allow(); });
  next.onclick = () => { const [url] = visits.next; if (url) location.href = url; };
  auto.onchange = () => { localStorage.setItem(setting, auto.checked ? 'yes' : 'no'); page = null; };
  const learn = async (disk, chosen) => { say.textContent = text.reading; const known = await visits.learn(disk, chosen); say.textContent = text.knows(known); await mark(); };
  async function choose() { const chosen = await window.showDirectoryPicker({ mode: 'readwrite', id: 'toppresenter' }); await learn(new PickedFolder(chosen), chosen); }
  folder.onclick = () => (canPick ? guarded(folder, choose) : files.click());
  files.onchange = () => guarded(folder, () => learn({ async *files() { for (const file of files.files) yield { path: file.webkitRelativePath.split('/').slice(1).join('/'), text: () => file.text() }; } }));

  async function mark() {
    const found = await visits.look(songLinks());
    const fresh = new Set();
    for (const [link, isNew] of found) {
      link.setAttribute(MARK, isNew ? 'new' : 'here');
      if (isNew) fresh.add(link.href);
    }
    marked = fresh.size;
    show();
  }

  // A page is looked at when it is another one, and again while it fills up: the
  // words of a song may come after the page.
  let page = null, tries = 0, links = 0, isBusy = false;
  const look = async () => {
    if (isBusy) return;
    isBusy = true;
    try {
      if (page !== location.href) { page = location.href; tries = 30; links = -1; marked = 0; saved = ''; show(); }
      const item = here();
      if (tries > 0 && item && auto.checked) { tries -= 1; if (await save(item, false)) tries = 0; }
      const now = songLinks().length;
      if (now !== links) { links = now; if (visits.folder || visits.known.size) await mark(); }
    } catch (error) { tries = 0; say.textContent = error.message; } finally { isBusy = false; }
  };

  opener.onclick = () => { open(); close.focus(); };
  close.onclick = () => { panel.hidden = true; opener.hidden = false; show(); opener.focus(); };
  root.append(make('style', { textContent: STYLE }), opener, panel);
  document.head.append(make('style', { textContent: MARKS(text) }));
  document.body.append(host);
  await look();
  setInterval(look, 1000);
}

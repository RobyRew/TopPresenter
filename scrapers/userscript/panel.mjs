// The panel of a userscript: the open song, or everything the site has. It is
// the command in a page, with the same modules under it.

import { Client } from '../lib/client.mjs';
import { fileName, Library } from '../lib/library.mjs';
import { run, summary } from '../lib/run.mjs';
import { Archive, download, PickedFolder } from './disk.mjs';
import { inLanguage, make, STYLE } from './look.mjs';

const EN = {
  open: 'Save to TopPresenter', this: 'Save this song', all: 'Everything on this site', choose: 'Choose what to save', search: 'Search', everything: 'All', only: 'Only what is not in the folder yet',
  start: 'Start', pause: 'Pause', go: 'Continue', stop: 'Stop', close: 'Close', saved: 'Saved', none: 'There is no song on this page.', reading: 'Reading the list…',
  of: 'of', keep: 'Leave this tab open until it is done.', ready: 'Import the result in TopPresenter with File ▸ Import.',
};
const RO = {
  open: 'Salvează pentru TopPresenter', this: 'Salvează cântarea', all: 'Tot ce are site-ul', choose: 'Alege ce salvezi', search: 'Caută', everything: 'Toate', only: 'Doar ce nu e încă în dosar',
  start: 'Începe', pause: 'Pauză', go: 'Continuă', stop: 'Oprește', close: 'Închide', saved: 'Salvat', none: 'Pe pagina aceasta nu e nicio cântare.', reading: 'Citesc lista…',
  of: 'din', keep: 'Lasă fila deschisă până la sfârșit.', ready: 'Importă rezultatul în TopPresenter din Fișier ▸ Import.',
};
export function start(site) {
  const text = inLanguage({ en: EN, ro: RO });
  const host = make('div'), root = host.attachShadow({ mode: 'closed' });
  const say = make('p', { role: 'status' }), bar = make('progress', { hidden: true });
  const client = () => new Client({ delay: site.delay, log: line => { say.textContent = line; } });
  const here = () => site.at?.(new URL(location.href), document) ?? null;

  // The song on the page.
  const one = make('button', { className: 'main', textContent: text.this });
  one.onclick = () => guarded(one, async () => {
    const item = here(), result = item && await site.read(client(), item, {});
    if (!result) { say.textContent = text.none; return; }
    download([JSON.stringify(result.document, null, 2)], `${fileName(result.name)}.${result.document.format === 'TopPresenter Bible' ? 'tpbible' : 'tpsong'}`, 'application/json');
    say.textContent = `${text.saved}: ${result.name}`;
  });

  // Many of them.
  const search = make('input', { type: 'search', placeholder: text.search, hidden: true, ariaLabel: text.search }), list = make('div', { className: 'list', hidden: true });
  const only = make('input', { type: 'checkbox', checked: true }), canPick = typeof window.showDirectoryPicker === 'function';
  const begin = make('button', { textContent: text.start, className: 'main' }), pause = make('button', { textContent: text.pause, hidden: true }), stop = make('button', { textContent: text.stop, hidden: true });
  const state = { isPaused: false, isStopped: false, wake: null };
  const control = { async next() { while (state.isPaused && !state.isStopped) await new Promise(done => { state.wake = done; }); return !state.isStopped; } };
  pause.onclick = () => { state.isPaused = !state.isPaused; pause.textContent = state.isPaused ? text.go : text.pause; if (!state.isPaused) state.wake?.(); };
  stop.onclick = () => { state.isStopped = true; state.wake?.(); };
  search.oninput = () => { const wanted = search.value.toLowerCase(); for (const row of list.children) row.hidden = !row.textContent.toLowerCase().includes(wanted); };

  let choices = null;
  const showChoices = async () => {
    if (!site.choices || choices) return;
    say.textContent = text.reading;
    choices = await site.choices(client());
    list.append(...choices.items.map(({ key, name, note = '' }) => make('label', {}, make('input', { type: 'checkbox', value: key }), make('span', { textContent: name }), make('small', { textContent: note }))));
    list.hidden = false; search.hidden = choices.items.length < 12; say.textContent = '';
  };
  begin.onclick = () => guarded(begin, async () => {
    // Asked for first: a browser shows the folder dialog only right after a click.
    const disk = canPick ? new PickedFolder(await window.showDirectoryPicker({ mode: 'readwrite', id: 'toppresenter' }), site.within) : new Archive(site.name);
    const chosen = [...list.querySelectorAll('input:checked')].map(box => box.value);
    Object.assign(state, { isPaused: false, isStopped: false });
    for (const button of [pause, stop, bar]) button.hidden = false;
    bar.removeAttribute('value'); say.textContent = text.keep;
    window.addEventListener('beforeunload', hold);
    try {
      const library = await new Library(disk, site.id).open();
      const options = { ...(chosen.length && { [choices.option]: chosen.join(',') }), ...(canPick && only.checked && { new: true }) };
      let total = options.ids ? chosen.length : 0;
      const report = await run(site, { client: client(), library, options, control, say: (_, at) => {
        if (at?.total) total = at.total;
        if (at?.done !== undefined) { if (total) { bar.max = total; bar.value = at.done; } say.textContent = `${at.done} ${text.of} ${total || '…'}. ${text.keep}`; }
      } });
      await disk.finish();
      say.textContent = [...summary(report), ...(report.new + report.changed ? [text.ready] : [])].join('\n'); say.style.whiteSpace = 'pre-wrap';
    } finally {
      window.removeEventListener('beforeunload', hold);
      for (const button of [pause, stop, bar]) button.hidden = true;
      pause.textContent = text.pause;
    }
  });
  const hold = event => event.preventDefault();
  async function guarded(button, work) {
    button.disabled = true;
    try { await work(); } catch (error) { if (error.name !== 'AbortError') say.textContent = error.message; } finally { button.disabled = false; }
  }

  const many = [make('b', { textContent: site.choices ? text.choose : text.all }), search, list, ...(canPick ? [make('label', {}, only, text.only)] : []), make('div', { className: 'row' }, begin, pause, stop)];
  const close = make('button', { textContent: text.close });
  const panel = make('section', { hidden: true, ariaLabel: 'TopPresenter' }, make('header', {}, make('b', { textContent: `${site.name} → TopPresenter` }), close), one, ...many, bar, say);
  const open = make('button', { className: 'open main', textContent: text.open });
  open.onclick = () => { panel.hidden = false; open.hidden = true; one.hidden = !here(); close.focus(); guarded(begin, showChoices); };
  close.onclick = () => { panel.hidden = true; open.hidden = false; open.focus(); };
  // Sites that change the page without loading it again.
  setInterval(() => { if (!panel.hidden) one.hidden = !here(); }, 1000);
  root.append(make('style', { textContent: STYLE }), open, panel);
  document.body.append(host);
}

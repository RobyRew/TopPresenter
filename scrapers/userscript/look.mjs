// What the panels of the userscripts look like, and how they are put on a page.

export const STYLE = `
:host { all: initial; position: fixed; right: 16px; bottom: 16px; z-index: 2147483000; color-scheme: light dark;
  --ground: light-dark(#fff, #1f1f22); --text: light-dark(#1d1d1f, #f5f5f7); --quiet: light-dark(#5f5f66, #a1a1a8); --line: light-dark(#d8d8de, #3c3c42); --accent: light-dark(#0062cc, #0a72e0); }
* { box-sizing: border-box; font: 13px/1.45 system-ui, sans-serif; color: inherit; }
button, input { border-radius: 8px; border: 1px solid var(--line); background: transparent; padding: 6px 12px; }
button { cursor: pointer; } button:disabled { opacity: .5; cursor: default; }
button.main { background: var(--accent); border-color: transparent; color: #fff; font-weight: 600; }
:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
.open { box-shadow: 0 4px 16px #0004; }
section { width: 320px; max-height: 70vh; display: flex; flex-direction: column; gap: 10px; padding: 14px; border-radius: 14px; border: 1px solid var(--line);
  background: var(--ground); color: var(--text); box-shadow: 0 10px 36px #0005; }
header, .row { display: flex; gap: 8px; align-items: center; } header { justify-content: space-between; } b { font-weight: 600; }
.row > button { flex: 1; } input[type=search] { width: 100%; } label { display: flex; gap: 8px; align-items: baseline; } label small { color: var(--quiet); }
.list { overflow: auto; min-height: 60px; max-height: 240px; border: 1px solid var(--line); border-radius: 8px; padding: 6px 8px; }
progress { width: 100%; accent-color: var(--accent); } p { margin: 0; color: var(--quiet); overflow-wrap: anywhere; } [hidden] { display: none !important; }`;

/** An element with its properties and what is in it. */
export const make = (tag, props = {}, ...children) => { const e = Object.assign(document.createElement(tag), props); e.append(...children); return e; };

/** In the language of the browser: Romanian or English. */
export const inLanguage = texts => (/^ro/i.test(navigator.language) ? texts.ro : texts.en);

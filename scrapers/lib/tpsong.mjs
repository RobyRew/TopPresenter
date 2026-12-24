// A song → the document TopPresenter imports. Empty fields are left out.

export const VERSION = '3.0.0';

const filled = value => {
  if (value === null || value === undefined || value === '' || value === false) return false;
  if (Array.isArray(value)) return value.length > 0;
  return typeof value === 'object' ? Object.keys(value).length > 0 : true;
};
export const compact = object => Object.fromEntries(Object.entries(object)
  .map(([key, value]) => [key, value && typeof value === 'object' && !Array.isArray(value) ? compact(value) : value])
  .filter(([, value]) => filled(value)));

/** `source`: the site. `extra`: what the format has no field for, under the site's own name. */
export function songDocument({ source, song, version, outline, extra }) {
  const { sections, arrangement, written, inferred, uneven } = outline;
  const isPlain = arrangement.join() === sections.map(s => s.id).join();
  const document = compact({
    ...song,
    versions: null,
    _extensions: { [extra.key]: compact({ ...extra.fields, writtenOrder: inferred ? written : null, unevenRepeats: uneven }) },
  });
  // Two spaces where one was meant. Above chords they are room for these.
  const single = line => (line.chords?.length || !/ {2}/.test(line.text) ? line : { ...line, text: line.text.trim().replace(/ {2,}/g, ' ') });
  document.versions = [{ name: '', ...compact(version), ...(isPlain ? {} : { arrangement }), sections: sections.map(s => ({ ...s, lines: s.lines.map(single) })) }];
  return {
    schemaVersion: '1.0.0', format: 'TopPresenter Song',
    exportInfo: { source, exportDate: new Date().toISOString(), exporterVersion: VERSION },
    song: document,
  };
}

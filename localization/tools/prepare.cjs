const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { decode } = require('./script-codec.cjs');
const { inspectSource } = require('./compatibility.cjs');
const root = process.env.UMINEKO_GAME_ROOT ? path.resolve(process.env.UMINEKO_GAME_ROOT) : path.resolve(__dirname, '../..');
const dir = path.resolve(__dirname, '..');
const backup = path.join(dir, 'en.file.before-episode-5');
const input = fs.readFileSync(fs.existsSync(backup) ? backup : path.join(root, 'en.file'));
const compatibility = inspectSource(input);
const source = decode(input).toString('utf8');
const lines = source.split('\n');
const arabic = /[\u0600-\u06ff\ufb50-\ufeff]/;
const starts = Array.from({ length: 8 }, (_, i) => lines.indexOf(`*umi${i + 1}_op`));
const storyEnd = lines.indexOf(';Episode ends');
if (starts.some(x => x < 0) || storyEnd < starts[7]) throw Error('Missing episode boundaries');
fs.mkdirSync(path.join(dir, 'extracted'), { recursive: true });
fs.mkdirSync(path.join(dir, 'reports'), { recursive: true });
fs.writeFileSync(path.join(dir, 'reference-script.txt'), source);
let label = '', scene = '', episode = 0;
const stories = Array.from({ length: 8 }, () => []);
const other = [];
const delimiterWarnings = [];
for (let index = 0; index < lines.length; index++) {
  const line = lines[index];
  if (/^\*/.test(line)) {
    label = line.slice(1);
    if (!/^d\d+$/.test(label)) scene = label;
    if (/^umi[1-8]_op$/.test(label)) episode = Number(label[3]);
  }
  if (index >= storyEnd) episode = 0;
  if (!/^d2?\s/.test(line)) continue;
  const parts = line.split('`');
  if (parts.length % 2 === 0) delimiterWarnings.push({ line: index + 1, id: label });
  const entry = { id: label, line: index + 1, scene, source: line, text: parts.filter((_, i) => i % 2), arabic: arabic.test(line) };
  (episode ? stories[episode - 1] : other).push(entry);
}
const summary = stories.map((entries, i) => {
  const counts = new Map();
  for (const entry of entries) counts.set(entry.id, (counts.get(entry.id) ?? 0) + 1);
  for (const entry of entries) if (counts.get(entry.id) > 1) entry.id = i >= 4 ? (compatibility.duplicateKeys[entry.line] ?? (() => { throw Error("Unmapped duplicate Answers label "+entry.id); })()) : `${entry.id}@${entry.line}`;
  fs.writeFileSync(path.join(dir, 'extracted', `ep${String(i + 1).padStart(2, '0')}.jsonl`), entries.map(x => JSON.stringify(x)).join('\n') + '\n');
  const text = entries.map(x => x.text.join(' ')).join(' ');
  return { episode: i + 1, firstLine: starts[i] + 1, endLine: i < 7 ? starts[i + 1] : storyEnd, dialogueBlocks: entries.length, arabicBlocks: entries.filter(x => x.arabic).length, approximateWords: text.replace(/\{[^{}]*\}/g, ' ').split(/\s+/).filter(Boolean).length };
});
const definitions = lines.map((line, i) => ({ line: i + 1, source: line })).filter(x => /^\s*(?:stralias|mov\s+\$)/.test(x.source) && x.source.includes('`'));
fs.writeFileSync(path.join(dir, 'extracted', 'interface-and-encyclopedia.jsonl'), definitions.map(x => JSON.stringify(x)).join('\n') + '\n');
fs.writeFileSync(path.join(dir, 'extracted', 'other-dialogue.jsonl'), other.map(x => JSON.stringify(x)).join('\n') + '\n');
const fonts = {};
for (const entry of stories.slice(0, 4).flat()) for (const m of entry.source.normalize('NFKC').matchAll(/\{f:7:([^{}]+)\}/g)) fonts[m[1]] = (fonts[m[1]] || 0) + 1;
const namedTerms = Object.entries(fonts).sort((a, b) => b[1] - a[1]);
const manifest = { sourceFile: 'en.file', sha256: crypto.createHash('sha256').update(input).digest('hex'), header: input.subarray(0, 4).toString('ascii'), decodedBytes: Buffer.byteLength(source), sourceLines: lines.length, episodes: summary, otherDialogueBlocks: other.length, interfaceDefinitions: definitions.length, delimiterWarnings, namedTerms };
fs.writeFileSync(path.join(dir, 'reports', 'inventory.json'), JSON.stringify(manifest, null, 2) + '\n');
console.log(JSON.stringify({ episodes: summary, interfaceDefinitions: definitions.length, otherDialogueBlocks: other.length }, null, 2));

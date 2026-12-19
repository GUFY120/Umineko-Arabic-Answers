const fs = require('node:fs');
const path = require('node:path');

// At the game's virtual render resolution, the dialogue region holds about
// 1800 pixels of 50 px glyph advances.
const maxLineWidth = 1800;
const fontSize = 50;
const rtlLineBreak = '{a:r:}{n}{a:r:}';

function readGlyphAdvances(fontPath) {
  const font = fs.readFileSync(fontPath);
  const tables = new Map();
  for (let i = 0; i < font.readUInt16BE(4); i++) {
    const entry = 12 + 16 * i;
    tables.set(font.toString('ascii', entry, entry + 4), font.readUInt32BE(entry + 8));
  }
  const head = tables.get('head'), hhea = tables.get('hhea'), hmtx = tables.get('hmtx'), cmap = tables.get('cmap');
  const units = font.readUInt16BE(head + 18);
  const numberOfAdvances = font.readUInt16BE(hhea + 34);
  let unicodeMap = -1;
  for (let i = 0; i < font.readUInt16BE(cmap + 2); i++) {
    const entry = cmap + 4 + 8 * i;
    const offset = cmap + font.readUInt32BE(entry + 4);
    if (font.readUInt16BE(offset) === 4 &&
        (font.readUInt16BE(entry) === 0 || font.readUInt16BE(entry) === 3 && font.readUInt16BE(entry + 2) === 1)) {
      unicodeMap = offset;
      break;
    }
  }
  if (unicodeMap === -1) throw Error(`No Unicode character map in ${fontPath}`);
  const count = font.readUInt16BE(unicodeMap + 6) / 2;
  const ends = unicodeMap + 14;
  const starts = ends + 2 * count + 2;
  const deltas = starts + 2 * count;
  const offsets = deltas + 2 * count;
  const cache = new Map();
  return (codePoint) => {
    if (cache.has(codePoint)) return cache.get(codePoint);
    let glyph = 0;
    for (let i = 0; i < count; i++) {
      if (codePoint > font.readUInt16BE(ends + 2 * i)) continue;
      const first = font.readUInt16BE(starts + 2 * i);
      if (codePoint < first) break;
      const offsetAddress = offsets + 2 * i;
      const rangeOffset = font.readUInt16BE(offsetAddress);
      const delta = font.readInt16BE(deltas + 2 * i);
      const mapped = rangeOffset ? font.readUInt16BE(offsetAddress + rangeOffset + 2 * (codePoint - first)) : codePoint;
      glyph = mapped ? (mapped + delta) & 0xffff : 0;
      break;
    }
    const width = glyph ? Math.ceil(fontSize * font.readUInt16BE(hmtx + Math.min(glyph, numberOfAdvances - 1) * 4) / units) : 0;
    cache.set(codePoint, width);
    return width;
  };
}

function createDialogueWrapper(fontDirectory) {
  const bodyAdvance = readGlyphAdvances(path.join(fontDirectory, 'font1.otf'));
  const nameAdvance = readGlyphAdvances(path.join(fontDirectory, 'font7.otf'));
  const japaneseAdvance = readGlyphAdvances(path.join(fontDirectory, 'font6.otf'));

  // Keep markup, including span boundaries, in place. Each word is measured
  // after shaping. A no-break span counts as one word, even when it has spaces.
  const tokens = /\{n\}|\{nobr:[^{}]*\}|\{e\/[^/]*\/|\{(?:a:[a-z]:|(?:c|f|m|p|w|y|n):[\da-fA-F-]+:|[a-z_]+:)|\{[^{}]*\}|[{}]|\s+|[^\s{}]+/gu;
  function width(token) {
    let pixels = 0;
    for (const character of token) {
      if (/\p{Mark}/u.test(character)) continue;
      const cp = character.codePointAt(0);
      pixels += Math.max(bodyAdvance(cp), nameAdvance(cp)) || japaneseAdvance(cp) || fontSize;
    }
    return pixels;
  }

  return function wrapDialogue(line) {
    const parts = line.split('`');
    let used = 0;
    let breaks = 0;
    for (let i = 1; i < parts.length - 1; i++) {
      if (parts[i - 1].trim() !== '{a:r:}' || parts[i + 1].trim() !== '{a:r:}' || !parts[i]) continue;
      const text = parts[i];
      if (/^(?:\s*\[[^\]]*\])+\s*$/u.test(text)) continue;
      let output = '', word = '', space = '', wordWidth = 0;
      function flushWord() {
        if (!word) return;
        const spaceWidth = width(space);
        if (used && wordWidth && used + spaceWidth + wordWidth > maxLineWidth) {
          // Finish right-to-left positioning before the engine starts a new row.
          output += rtlLineBreak;
          used = 0;
          breaks++;
        } else {
          output += space;
          used += spaceWidth;
        }
        output += word;
        used += wordWidth;
        word = '';
        wordWidth = 0;
        space = '';
      }
      for (const match of text.matchAll(tokens)) {
        const token = match[0];
        if (token === '{n}') {
          flushWord();
          output += space + rtlLineBreak;
          breaks++;
          space = '';
          used = 0;
        } else if (/^\s/u.test(token)) {
          flushWord();
          space += token;
        } else {
          word += token;
          if (token.startsWith('{nobr:')) wordWidth += width(token.slice(6, -1));
          else if (token[0] !== '{' && token !== '}') wordWidth += width(token);
        }
      }
      flushWord();
      used += width(space);
      parts[i] = output + space;
    }
    return { line: breaks ? parts.join('`') : line, breaks };
  };
}

module.exports = { createDialogueWrapper };

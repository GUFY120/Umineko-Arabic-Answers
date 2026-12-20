const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { decode, encode } = require('./script-codec.cjs');
const { inspectSource } = require('./compatibility.cjs');
const { createDialogueWrapper } = require('./dialogue-wrap.cjs');
const { canonicalize } = require('./normalize-terminology.cjs');
const root = process.env.UMINEKO_GAME_ROOT ? path.resolve(process.env.UMINEKO_GAME_ROOT) : path.resolve(__dirname, '../..');
const base = path.resolve(__dirname, '..');
const artworkDirectory = process.env.UMINEKO_ARTWORK_DIRECTORY || 'localization/build/artwork';
if (artworkDirectory !== 'localization/build/artwork' && !/^um-arabic-answers\/v-[0-9a-f]{12}\/artwork$/.test(artworkDirectory)) {
  throw Error('Invalid isolated artwork directory');
}
const backup = path.join(base, 'en.file.before-episode-5');
const original = fs.readFileSync(fs.existsSync(backup) ? backup : path.join(root, 'en.file'));
const compatibility = inspectSource(original);
const preserveQuestions = compatibility.mode === 'preserve-questions';
const reference = fs.readFileSync(path.join(base, 'reference-script.txt'));
if (!decode(original).equals(reference)) throw Error('Game script changed after extraction. Reconcile before building.');
const source = reference.toString('utf8');
const sourceLines = source.split('\n');
const lines = [...sourceLines];
const inventory = JSON.parse(fs.readFileSync(path.join(base, 'reports', 'inventory.json'), 'utf8'));
const answerEpisodes = inventory.episodes.filter(({ episode }) => episode >= 5);
const out = path.join(base, 'build');
const translations = {};
for (const name of fs.readdirSync(path.join(base, 'translations')).filter(x => x.endsWith('.json')).sort()) {
  const entries = JSON.parse(fs.readFileSync(path.join(base, 'translations', name), 'utf8'));
  for (const [id, text] of Object.entries(entries)) {
    if (translations[id]) throw Error(`Duplicate translation: ${id}`);
    translations[id] = text;
  }
}
// Arabic is pre-shaped, in logical order, matching the installed Questions arc.
// The renderer handles direction through the existing {a:r:} convention.
const forms = new Map();
for (let cp = 0xfe80; cp <= 0xfef4; cp++) {
  const shaped = String.fromCodePoint(cp), normal = shaped.normalize('NFKC');
  if ([...normal].length !== 1) continue;
  if (!forms.has(normal)) forms.set(normal, []);
  forms.get(normal).push(shaped);
}
forms.set('ـ', ['ـ', 'ـ', 'ـ', 'ـ']);
for (let cp = 0xfef5; cp <= 0xfefc; cp += 2) forms.set(String.fromCodePoint(cp).normalize('NFKC'), [String.fromCodePoint(cp), String.fromCodePoint(cp + 1)]);
function shapeWord(word) {
  const letters = [];
  for (const char of word) {
    if (/\p{Mark}/u.test(char) && letters.length) letters[letters.length - 1].marks += char;
    else if (/[آأإا]/.test(char) && letters.at(-1)?.char === 'ل' && !letters.at(-1).marks) letters[letters.length - 1].char += char;
    else letters.push({ char, marks: '' });
  }
  return letters.map((item, i) => {
    const f = forms.get(item.char);
    if (!f) return item.char + item.marks;
    const prev = forms.get(letters[i - 1]?.char), next = forms.get(letters[i + 1]?.char);
    const left = !!prev && prev.length === 4 && f.length >= 2;
    const right = f.length === 4 && !!next && next.length >= 2;
    return f[left ? (right ? 3 : 1) : (right ? 2 : 0)] + item.marks;
  }).join('');
}
function shape(text) {
  return text.normalize('NFKC').replace(/[\u0621-\u063a\u0640-\u065f\u0671-\u06d3]+/g, shapeWord);
}
function tagSkeleton(text) {
  // The English source embeds editorial notes about adapting its word puzzles.
  const displayed = text.replace(/\{NOTE:[^{}]*\}|\{FIXME\?\}/g, '');
  return (displayed.match(/\{ruby:|\{(?:[\d-]+\}|[a-z_]+(?::(?:[a-z](?=:)|\d+(?=[:}])))*:?)?|\}/gi) || []).join('|');
}
function inlineRuby(text) {
  // Ruby annotations disrupt the engine's right-to-left line layout. Keep
  // both readings in the same text run, including any nested font markup.
  let start = text.indexOf('{ruby:');
  while (start !== -1) {
    const annotationStart = start + '{ruby:'.length;
    let separator = -1;
    let depth = 0;
    let end = annotationStart;
    for (; end < text.length; end++) {
      const char = text[end];
      if (char === '}' && depth === 0) break;
      if (char === '{') depth++;
      else if (char === '}') depth--;
      else if (char === ':' && depth === 0 && separator === -1) separator = end;
    }
    if (separator === -1 || end === text.length) throw Error(`Malformed ruby annotation: ${text}`);
    const annotation = text.slice(annotationStart, separator).trim();
    const reading = text.slice(separator + 1, end).trim();
    if (!annotation || !reading) throw Error(`Empty ruby annotation: ${text}`);
    text = text.slice(0, start) + reading + ' (' + annotation + ')' + text.slice(end + 1);
    start = text.indexOf('{ruby:', start);
  }
  return text;
}
function render(text) {
  // Font 7 is the Questions arc's explicit font for Arabic names.
  // The Questions arc stores Chiester identifiers reversed inside RTL dialogue (014 for 410).
  const display = text.replace(/شياستر([0-9]+)/gu, (_,digits) => 'شياستر'+[...digits].reverse().join(''));
  return '`{a:r:}`' + shape(display.replace(/\{f:5:/g, '{f:7:')) + '`{a:r:}`';
}
const changed = [], used = new Set();
const rubyDirectionFixes = [];
let label = '', scene = '';
for (let index = 0; index < lines.length; index++) {
  if (/^\*/.test(lines[index])) {
    label = lines[index].slice(1);
    if (!/^d\d+$/.test(label)) scene = label;
  }
  if (!/^d2?\s/.test(lines[index])) continue;
  if (preserveQuestions && (index < compatibility.starts[4] || index >= compatibility.end)) continue;
  const translationKey = compatibility.duplicateKeys[index+1] ?? label;
  if (!translations[translationKey]) {
    // The existing Questions text is already shaped. Only change its ruby
    // markup when the containing segment is explicitly right-to-left.
    if (!lines[index].includes('{ruby:') || !lines[index].includes('{a:r:}')) continue;
    const parts = lines[index].split('`');
    let segments = 0;
    for (let i = 1; i < parts.length - 1; i++) {
      if (parts[i - 1].trim() !== '{a:r:}' || !parts[i].includes('{ruby:')) continue;
      parts[i] = inlineRuby(parts[i]);
      segments++;
    }
    if (segments) {
      lines[index] = parts.join('`');
      rubyDirectionFixes.push({ id: label, line: index + 1, existingArabic: true, segments });
    }
    continue;
  }
  if (used.has(translationKey)) throw Error(`Non-unique source label: ${translationKey}`);
  const episode = answerEpisodes.find(({ firstLine, endLine }) => firstLine <= index + 1 && index + 1 <= endLine);
  if (!episode) throw Error(`Attempt to modify outside Answers arc: ${label} / ${scene}`);
  const parts = lines[index].split('`');
  const originals = parts.filter((_, i) => i % 2), replacement = translations[translationKey];
  if (originals.length !== replacement.length) throw Error(`Text segment count differs at ${label}: ${originals.length} vs ${replacement.length}`);
  for (let i = 0; i < replacement.length; i++) {
    if (replacement[i].includes('`') || /[\r\n]/.test(replacement[i])) throw Error(`Unexpected script delimiter in ${label}`);
    if (tagSkeleton(originals[i]) !== tagSkeleton(replacement[i])) throw Error(`Formatting tags differ at ${label}[${i}]: ${tagSkeleton(originals[i])} vs ${tagSkeleton(replacement[i])}`);
    parts[i * 2 + 1] = replacement[i];
  }
  const rubySegments = replacement.filter(text => text.includes('{ruby:')).length;
  if (rubySegments) rubyDirectionFixes.push({ id: label, line: index + 1, existingArabic: false, segments: rubySegments });
  // All command segments, including voice IDs, waits, and page breaks, remain byte-identical.
  let output = parts[0];
  for (let i = 1; i < parts.length; i += 2) output += render(inlineRuby(parts[i])) + parts[i + 1];
  changed.push({ id: translationKey, line: index + 1, episode: episode.episode, scene, segments: replacement.length });
  used.add(translationKey);
  lines[index] = output;
}
for (const id of Object.keys(translations)) if (!used.has(id)) throw Error(`Unmatched translation: ${id}`);

const wrapDialogue = createDialogueWrapper(path.join(root, 'fonts'));
const dialogueWraps = [];
for (let index = 0; index < lines.length; index++) {
  if (preserveQuestions && (index < compatibility.starts[4] || index >= compatibility.end)) continue;
  const line = lines[index];
  if (!/^d2?\s/u.test(line) || !line.includes('{a:r:}')) continue;
  const wrapped = wrapDialogue(line);
  if (!wrapped.breaks) continue;
  if (wrapped.line.replace(/\{a:r:\}|\{n\}|\s/gu, '') !== line.replace(/\{a:r:\}|\{n\}|\s/gu, '')) {
    throw Error(`Dialogue wrapping altered text or commands at line ${index + 1}`);
  }
  lines[index] = wrapped.line;
  dialogueWraps.push({ line: index + 1, breaks: wrapped.breaks });
}

const assets = JSON.parse(fs.readFileSync(path.join(base, 'artwork-text.json'), 'utf8'));
const changedAssets = [];
const assetAliases = new Set();
const artworkLines = new Map();
for (let i = 0; i < lines.length; i++) {
  if (!lines[i].startsWith('stralias ')) continue;
  const alias = lines[i].slice(9, lines[i].indexOf(','));
  if (!artworkLines.has(alias)) artworkLines.set(alias, []);
  artworkLines.get(alias).push(i);
}
const encyclopedia = JSON.parse(fs.readFileSync(path.join(base, 'ep05-encyclopedia.json'), 'utf8'));
const encyclopedia6 = JSON.parse(fs.readFileSync(path.join(base, 'ep06-encyclopedia.json'), 'utf8'));
const encyclopedia7 = JSON.parse(fs.readFileSync(path.join(base, 'ep07-encyclopedia.json'), 'utf8'));
const encyclopedia8 = JSON.parse(fs.readFileSync(path.join(base, 'ep08-encyclopedia.json'), 'utf8'));
const changedEncyclopedia = [];
function aliasLine(alias) {
  const indices = artworkLines.get(alias) ?? [];
  if (indices.length !== 1) throw Error(`Expected one definition at ${alias}, found ${indices.length}`);
  return indices[0];
}
function setInterfaceAlias(alias, content, trailingBacktick = false) {
  const index = aliasLine(alias);
  if (changedEncyclopedia.some(entry => entry.alias === alias) || /["`\r\n]/u.test(content)) {
    throw Error(`Duplicate or invalid encyclopedia text: ${alias}`);
  }
  if (!/[\ufe80-\ufefc]/u.test(content)) throw Error(`Missing Arabic in ${alias}`);
  const suffix = trailingBacktick ? '`"' : '"';
  const backtick = lines[index].indexOf('`');
  const prefixEnd = backtick === -1 ? lines[index].indexOf('"') : backtick;
  lines[index] = lines[index].slice(0, prefixEnd + 1) + content + suffix;
  changedEncyclopedia.push({ alias, line: index + 1 });
}
function visualArabic(text) {
  const clusters = shape(text).match(/\{f:6:[^{}]+\}|\p{Number}+(?:[/:–.-]\p{Number}+)*|[\p{Script=Latin}]+|\P{Mark}\p{Mark}*|\p{Mark}/gu) ?? [];
  const mirrored = { '(': ')', ')': '(', '«': '»', '»': '«' };
  return clusters.reverse().map(cluster => mirrored[cluster] ?? cluster).join('');
}
// Normalize inherited Question-arc card wording for its Answer-arc copy only.
// Reverse Arabic visual runs by presentation-form clusters, preserving every script tag.
function canonicalizeInherited(content) {
  return content.replace(/[\p{Script=Arabic}\p{Mark} ]+/gu, run => {
    if (!/[\p{Script=Arabic}]/u.test(run)) return run;
    const text = (run.match(/\P{Mark}\p{Mark}*|\p{Mark}/gu) ?? []).reverse().join('').normalize('NFKC');
    const revised = canonicalize(text, 'inherited profile');
    return revised === text ? run : visualArabic(revised);
  });
}
const speakerNameChanges = [];
// A few shared pre-existing speaker labels conflict with the Questions arc's
// own character cards and dialogue; the standard is the documented glossary.
const speakerNames = {
  name_ron:'رونوف',
  name_go2:'الخدم الماعز',
  name_kaw:'القبطان كاواباتا',
  name_pro:'الأستاذ أوتسوكي',
  name_wil:'ويلارد رايت',
  name_bu3:'هاتشيجو توهيا',
  name_eri:'فورودو إريكا',
  name_dla:'ديلانور',
  name_ger:'غيرترود'
};
for (const [alias, name] of (preserveQuestions ? [] : Object.entries(speakerNames))) {
  const index=aliasLine(alias);
  if (!/^stralias [^,]+,"\{f:5:[^{}]+\}"$/u.test(lines[index])) throw Error('Unexpected speaker alias '+alias);
  const before=lines[index];
  lines[index]='stralias '+alias+',"'+ '{f:5:'+visualArabic(name)+'}'+'"';
  if(lines[index]!==before) speakerNameChanges.push({alias,line:index+1});
}
function wrapArabic(paragraph, width) {
  let row = '';
  const rows = [];
  for (const word of paragraph.split(' ')) {
    const candidate = row ? row + ' ' + word : word;
    if (row && shape(candidate).replace(/\p{Mark}/gu, '').length > width) {
      rows.push(row);
      row = word;
    } else {
      row = candidate;
    }
  }
  rows.push(row);
  return rows.map(visualArabic).join('{n}');
}
for (const suffix of encyclopedia.reuse) {
  const alias = `chars_5_${suffix}`;
  if (preserveQuestions) {
    const earlier = lines[aliasLine(`chars_4_${suffix}`)];
    setInterfaceAlias(alias, earlier.slice(earlier.indexOf('`') + 1).replace(/"+$/u, ''));
  } else {
    const earlier = lines[aliasLine(`chars_4_${suffix}`)];
    setInterfaceAlias(alias, canonicalizeInherited(earlier.slice(earlier.indexOf('`') + 1).replace(/"+$/u, '')));
  }
}
function renderCharacter(alias, [name, ...paragraphs]) {
  const japanese = lines[aliasLine(alias)].match(/\{p:4:([^{}]+)\}\)/u)?.[1];
  const heading = japanese ? `({p:4:{f:6:${japanese}}}) ` : '';
  const body = paragraphs.map(paragraph => wrapArabic(paragraph, 52)).join('{n}');
  setInterfaceAlias(alias, `{p:3:${heading}{a:c:{f:5:${visualArabic(name)}}{n}{n}{f:5:${body}}}}`);
}
for (const [suffix, body] of Object.entries(encyclopedia.characters)) {
  renderCharacter(`chars_5_${suffix}`, body);
}
function aliasContent(line) {
  return line.slice(line.indexOf('`') + 1, line.lastIndexOf('"'));
}
const profileReuse = {
  chars_6_3_enj_2: 'chars_6_3_enj_1',
  chars_7_kin_1: 'chars_5_kin_1',
  chars_8_but_1: 'chars_6_but_1',
  chars_8_jes_1: 'chars_6_jes_1',
  chars_8_2_dla_1: 'chars_6_2_dla_1',
  chars_8_2_goa_1: 'chars_6_2_goa_1',
  chars_8_2_ger_1: 'chars_6_2_ger_1',
  chars_8_2_cor_1: 'chars_6_2_cor_1',
  chars_8_2_s00_1: 'chars_6_2_s00_1',
  chars_8_2_s41_1: 'chars_6_2_s41_1',
  chars_8_2_s45_1: 'chars_6_2_s45_1',
  chars_8_2_s55_1: 'chars_6_2_s55_1',
  chars_8_2_s55_2: 'chars_6_2_s55_2',
  chars_8_2_fea_2: 'chars_6_3_fea_2'
};
for (const [episode, entries] of [[6, encyclopedia6], [7, encyclopedia7], [8, encyclopedia8]]) {
  const prefix = `chars_${episode}_`;
  for (const alias of artworkLines.keys()) {
    if (!alias.startsWith(prefix)) continue;
    const definition = sourceLines[aliasLine(alias)];
    if (!definition.includes('`') || !definition.includes('{n}{n}')) continue;
    const suffix = alias.slice(prefix.length);
    const entry = entries.characters[suffix];
    if (entry) {
      renderCharacter(alias, entry);
      continue;
    }
    const earlier = profileReuse[alias] ?? `chars_${episode - 1}_${suffix}`;
    if (aliasContent(definition) !== aliasContent(sourceLines[aliasLine(earlier)])) {
      throw Error(`Episode ${episode} character still needs translation: ${alias}`);
    }
    setInterfaceAlias(alias, canonicalizeInherited(aliasContent(lines[aliasLine(earlier)])));
  }
}
for (const [episode, entries] of [[5, encyclopedia], [6, encyclopedia6], [7, encyclopedia7], [8, encyclopedia8]]) {
  for (const [index, [title, ...paragraphs]] of entries.tips.entries()) {
    const number = index + 1;
    const body = paragraphs.map(paragraph => wrapArabic(paragraph, 65)).join('{n}');
    setInterfaceAlias(`r_tips_${episode}_${number}`, `{p:13:{fit}{w:700:}{f:5:${visualArabic(title)}}}`);
    setInterfaceAlias(`tips_${episode}_${number}_1`, `{p:5:{a:c:{f:5:${visualArabic(title)}{n}{n}${body}}}}`);
  }
  for (const [index, paragraphs] of entries.grimoire.entries()) {
    const body = paragraphs.map(paragraph => wrapArabic(paragraph, 57)).join('{n}');
    setInterfaceAlias(`grim_${episode}_${index + 1}_1`, `{p:5:{a:c:{f:5:${body}}}}`);
  }
}
for (let number = 1; number <= 3; number++) {
  setInterfaceAlias('tips_8_' + number + '_1', '{p:5:{a:c:{f:5:' + visualArabic('الحلقة الثامنة') + '}}}');
}
const episode8BonusLabels = {
  "Disclaimer: This is nothing but a performance test (=": "تنبيه: هذا مجرّد اختبارٍ للأداء =)",
  "Choose your character": "اختر شخصيّتك",
  "On next reload: Golden Bullets": "التعبئة التالية: رصاصات ذهبيّة",
  "RECHARGING": "جارٍ التلقيم",
  "Level 1 cleared!": "اجتزت المستوى 1!",
  "Level 2 cleared!": "اجتزت المستوى 2!",
  "Level 3 cleared!": "اجتزت المستوى 3!",
  "Level 1": "المستوى 1",
  "Level 2": "المستوى 2",
  "Level 3": "المستوى 3",
  "You undoubtedly failed!": "لقد فشلت بلا شكّ!",
  "You do not have enough wisdom to make any sense of it.": "لا تملك ما يكفي من الحكمة لتفهم هذا.",
  "It takes energy to achieve your goals.": "يتطلّب بلوغ أهدافك بذل الجهد.",
  "You cannot destroy magic with mere iron.": "لا يمكنك تحطيم السحر بمجرّد الحديد.",
  "Goals are not achieved by waiting around.": "لا تتحقّق الأهداف بمجرّد الانتظار.",
  "Golden bullets are effective for making peppered rabbit.": "الرصاصات الذهبيّة فعّالة في إعداد الأرنب بالفلفل.",
  "It is useless to just stand and wait forever.": "لا جدوى من الوقوف والانتظار إلى الأبد.",
  "Choose a slice of cake": "اختر قطعةً من الكعكة",
  "Bern shell": "صدفة بيرن",
  "Loop nipah": "نيباه متكرّرة",
  "Mizugi outfit": "زيّ السباحة",
  "MwangaGamer style": "أسلوب MangaGamer",
  "Kakerapedia": "موسوعة الشظايا",
  "Maid control help": "مساعدة التحكّم بالخادمة",
  "Return to Hinamizawa": "العودة إلى هيناميزاوا",
  "Omake 1": "إضافة 1",
  "Omake 2": "إضافة 2",
  "Omake 3": "إضافة 3",
  "Omake 4": "إضافة 4",
  "Leave this place": "غادر هذا المكان",
  "Would you like to enjoy the Chiru trailer?": "أتودّ مشاهدة العرض الدعائيّ لأرك الأجوبة؟"
};
const changedEpisode8BonusLabels = [];
for (let i = compatibility.starts[7]; i < compatibility.end; i++) {
  if (!lines[i].includes('\":s;') || /^d2? /u.test(lines[i])) continue;
  const before = lines[i];
  for (const [english, arabic] of Object.entries(episode8BonusLabels)) if (lines[i].includes(english)) lines[i] = lines[i].replace(english, visualArabic(arabic));
  if (lines[i] !== before) changedEpisode8BonusLabels.push(i + 1);
}
if (changedEpisode8BonusLabels.length !== compatibility.bonusCount) throw Error('Unexpected Episode 8 bonus text count');
const episodeHeadings = {
  5: 'الحلقة الخامسة. نهاية الساحرة الذهبيّة.',
  6: 'الحلقة السادسة. فجر الساحرة الذهبيّة.',
  7: 'الحلقة السابعة. مرثيّة الساحرة الذهبيّة.',
  8: 'الحلقة الثامنة. غسق الساحرة الذهبيّة.'
};
for (const card of assets.filter(({ alias }) => /^r_click_chapters_[5678]_/u.test(alias))) {
  const [, episode, suffix] = card.alias.match(/^r_click_chapters_([5678])_(.+)$/u);
  const id = /^\d+$/u.test(suffix) ? suffix.padStart(2, '0') : suffix;
  const [, title, date] = card.body;
  const time = date?.match(/\d{1,2}:\d{2}/u)?.[0];
  const day = time ? (date.startsWith('السبت') ? 'السبت 4/10' : 'الأحد 5/10') : '';
  const text = [episodeHeadings[episode], day ? `${day}، ${time}،` : '', title].filter(Boolean).join(' ');
  setInterfaceAlias(`save_${episode}_${id}`, `{p:30:{f:8:${visualArabic(text)}}}`, true);
  if ((episode === '7' || episode === '8') && (suffix === 'op' || /^\d+$/u.test(suffix))) {
    setInterfaceAlias(`scenario_${episode}_${suffix}`, `{f:8:${visualArabic(title)}}`);
  }
}
const episode5Encyclopedia = [...artworkLines.keys()].filter(alias =>
  /^(?:r_tips|tips|chars|save)_5_/u.test(alias) ||
  /^grim_5_/u.test(alias) && lines[aliasLine(alias)].includes('`')
);
const changedEncyclopediaAliases = new Set(changedEncyclopedia.map(({ alias }) => alias));
for (const alias of episode5Encyclopedia) {
  if (!changedEncyclopediaAliases.has(alias)) throw Error(`Missing Episode 5 encyclopedia translation: ${alias}`);
}
// These two pre-existing Questions aliases terminate their string literals early.
const quoteRepairs = [
  { alias: 'grim_3_1_1', quoteCount: 4, replacements: ['«', '»'] },
  { alias: 'chars_4_2_wal_1', quoteCount: 3, replacements: [''] }
];
const compatibilityChanges = (preserveQuestions ? [] : quoteRepairs).map(({ alias, quoteCount, replacements }) => {
  const index = aliasLine(alias);
  const parts = lines[index].split('"');
  if (parts.length !== quoteCount + 1) throw Error(`Unexpected quotation syntax in ${alias}`);
  lines[index] = parts[0] + '"' + parts.slice(1, -1)
    .map((part, i) => part + (replacements[i] ?? ''))
    .join('') + '"' + parts.at(-1);
  return { alias, line: index + 1 };
});
for (const { alias, source: image } of assets) {
  if (!/^\w+$/.test(alias) || assetAliases.has(alias)) throw Error(`Invalid or duplicate artwork alias: ${alias}`);
  assetAliases.add(alias);
  const oldPath = image.replaceAll('/', '\\');
  const newPath = artworkDirectory.replaceAll('/', '\\') + '\\' + alias + '.png';
  const oldBytes = fs.readFileSync(path.join(root, image));
  const newBytes = fs.readFileSync(path.join(out, 'artwork', `${alias}.png`));
  if (!oldBytes.subarray(0, 8).equals(newBytes.subarray(0, 8)) ||
      !oldBytes.subarray(16, 24).equals(newBytes.subarray(16, 24))) {
    throw Error(`Localized artwork size or format differs at ${alias}`);
  }
  const indices = (artworkLines.get(alias) ?? []).filter(i => lines[i].includes(oldPath));
  if (indices.length !== 1) throw Error(`Expected one artwork definition at ${alias}, found ${indices.length}`);
  const [index] = indices;
  lines[index] = lines[index].replace(oldPath, newPath);
  changedAssets.push({ alias, line: index + 1, from: oldPath, to: newPath });
}
if (preserveQuestions) {
  for (let i = compatibility.starts[0]; i < compatibility.starts[4]; i++)
    if (lines[i] !== sourceLines[i]) throw Error('Questions Arc changed at line '+(i+1));
  const allowed = new Set([...changedAssets,...changedEncyclopedia].map(x=>x.line-1));
  for (let i=0;i<lines.length;i++)
    if ((i<compatibility.starts[4] || i>=compatibility.end) && lines[i]!==sourceLines[i] && !allowed.has(i))
      throw Error('Unexpected modification outside Answers Arc at '+(i+1));
}
const rebuilt = Buffer.from(lines.join('\n'), 'utf8');
const candidate = encode(rebuilt, original);
if (!decode(candidate).equals(rebuilt)) throw Error('Encoded candidate failed round-trip');
const changedLines = new Set([...changed, ...changedAssets, ...changedEncyclopedia, ...compatibilityChanges, ...rubyDirectionFixes, ...dialogueWraps, ...changedEpisode8BonusLabels.map(line => ({line})), ...speakerNameChanges].map(x => x.line - 1));
for (let i = 0; i < lines.length; i++) if (!changedLines.has(i) && lines[i] !== sourceLines[i]) throw Error(`Unexpected change at ${i + 1}`);
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(path.join(out, 'en.answers-preview.file'), candidate);
const episode5Input = fs.readFileSync(path.join(base, 'extracted', 'ep05.jsonl'), 'utf8').trimEnd().split('\n').map(row => JSON.parse(row));
const missingEpisode5 = episode5Input.filter(({ id }) => !used.has(id));
const episode6Input = fs.readFileSync(path.join(base, 'extracted', 'ep06.jsonl'), 'utf8').trimEnd().split('\n').map(row => JSON.parse(row));
const missingEpisode6 = episode6Input.filter(({ id }) => !used.has(id));
const episode7Input = fs.readFileSync(path.join(base, 'extracted', 'ep07.jsonl'), 'utf8').trimEnd().split('\n').map(row => JSON.parse(row));
const missingEpisode7 = episode7Input.filter(({ id }) => !used.has(id));
const episode8Input = fs.readFileSync(path.join(base, 'extracted', 'ep08.jsonl'), 'utf8').trimEnd().split('\n').map(row => JSON.parse(row));
const missingEpisode8 = episode8Input.filter(({ id }) => !used.has(id));
const report = {
  compatibilityMode: compatibility.mode,
  episode8BonusLabels: changedEpisode8BonusLabels.length,
  speakerNameChanges,
  status: missingEpisode5.length ? 'partial-episode-5' : 'episode-5-text-complete',
  sourceSha256: crypto.createHash('sha256').update(original).digest('hex'),
  candidateSha256: crypto.createHash('sha256').update(candidate).digest('hex'),
  translatedBlocks: changed.length,
  translatedSegments: changed.reduce((s, x) => s + x.segments, 0),
  episode5Blocks: episode5Input.length,
  missingEpisode5Blocks: missingEpisode5.map(({ id }) => id),
  episode6Blocks: episode6Input.length,
  translatedEpisode6Blocks: episode6Input.length - missingEpisode6.length,
  missingEpisode6Blocks: missingEpisode6.map(({ id }) => id),
  episode7Blocks: episode7Input.length,
  translatedEpisode7Blocks: episode7Input.length - missingEpisode7.length,
  missingEpisode7Blocks: missingEpisode7.map(({ id }) => id),
  episode8Blocks: episode8Input.length,
  translatedEpisode8Blocks: episode8Input.length - missingEpisode8.length,
  missingEpisode8Blocks: missingEpisode8.map(({ id }) => id),
  translatedEncyclopedia: changedEncyclopedia.filter(({ alias }) => !alias.startsWith('save_')).length,
  translatedSaveTitles: changedEncyclopedia.filter(({ alias }) => alias.startsWith('save_')).length,
  compatibilityChanges,
  rubyDirectionFixes,
  dialogueWraps,
  translatedArtwork: changedAssets.length,
  unchangedOtherLines: lines.length - changedLines.size,
  roundTripVerified: true,
  encyclopedia: changedEncyclopedia,
  artwork: changedAssets,
  changed
};
fs.writeFileSync(path.join(base, 'reports', 'build.json'), JSON.stringify(report, null, 2) + '\n');
console.log(JSON.stringify({ ...report, changed: undefined }, null, 2));

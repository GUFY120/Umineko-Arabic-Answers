const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { decode } = require('./script-codec.cjs');
const manifest = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'portable-compatibility.json'), 'utf8'));
const hash = value => crypto.createHash('sha256').update(value).digest('hex');
function inspectSource(input) {
  const decoded = decode(input);
  const text = decoded.toString('utf8');
  if (!Buffer.from(text, 'utf8').equals(decoded)) throw Error('Script is not valid UTF-8.');
  const lines = text.split('\n');
  const starts = Array.from({length:8}, (_,i) => lines.indexOf('*umi'+(i+1)+'_op'));
  const end = lines.indexOf(';Episode ends');
  if (starts.some((v,i) => v<0 || i>0 && v<=starts[i-1]) || end<=starts[7]) throw Error('Missing or unordered episode boundaries.');
  const digest = hash(input);
  const duplicateKeys = {};
  const encountered = new Map();
  // Compare ordered labels and every complete dialogue command (including
  // original English, voices, waits and formatting), allowing non-dialogue
  // lines to shift. Never guess which dialogue belongs to a translation.
  for (let ep=4;ep<8;ep++) {
    const dialogs=[], labels=[];
    let label='';
    for(let i=starts[ep];i<(ep===7?end:starts[ep+1]);i++){
      const line=lines[i];
      if(line.startsWith('*')){label=line.slice(1);labels.push(line)}
      if(!/^d2?\s/.test(line))continue;
      dialogs.push([label,line]);
      if(Object.prototype.hasOwnProperty.call(manifest.duplicateIds,label)){
        const n=encountered.get(label)||0;
        const key=manifest.duplicateIds[label][n];
        if(!key)throw Error('Ambiguous duplicate dialogue: '+label);
        encountered.set(label,n+1);duplicateKeys[i+1]=key;
      }
    }
    if(hash(JSON.stringify(dialogs))!==manifest.dialogueHashes[ep-4] ||
       hash(JSON.stringify(labels))!==manifest.labelHashes[ep-4])
      throw Error('Unsupported dialogue or label structure in Episode '+(ep+1)+'. No game files changed.');
  }
  const bonusCounts = {};
  for(let i=starts[7];i<end;i++){
    const h=hash(lines[i]);
    if(Object.prototype.hasOwnProperty.call(manifest.bonusHashes,h))
      bonusCounts[h]=(bonusCounts[h]||0)+1;
  }
  for(const [h,n] of Object.entries(manifest.bonusHashes))
    if(bonusCounts[h]!==n)throw Error('Incompatible Episode 8 bonus text.');
  for(const [label,keys] of Object.entries(manifest.duplicateIds))
    if(encountered.get(label)!==keys.length)throw Error('Missing duplicate dialogue '+label);
  if (digest === manifest.referenceSha256) return {mode:'reference', sourceSha256:digest, starts, end, offset:0, duplicateKeys, bonusCount:manifest.bonusCount};
  const found = new Map();
  for (const line of lines) {
    if (!line.startsWith('stralias ')) continue;
    const alias = line.slice(9,line.indexOf(','));
    if (!Object.prototype.hasOwnProperty.call(manifest.aliasHashes,alias)) continue;
    if (found.has(alias)) throw Error('Duplicate target alias: '+alias);
    found.set(alias,hash(line));
  }
  for (const [alias,expected] of Object.entries(manifest.aliasHashes))
    if (found.get(alias)!==expected) throw Error('Incompatible Answers Arc definition: '+alias);
  // Inherited profiles are read from the user's existing Questions
  // translation, never bundled or replaced with another team's translation.
  for(const alias of manifest.inheritedAliases){
    const matches=lines.filter(line=>line.startsWith('stralias '+alias+','));
    if(matches.length!==1)throw Error('Missing or duplicate inherited Questions profile: '+alias);
    const line=matches[0],start=line.indexOf('`'),endQuote=line.lastIndexOf('"');
    const content=line.slice(start+1).replace(/"+$/u, '');
    if(start<0||endQuote<=start||/["`\r\n]/u.test(content)||!/[\ufe80-\ufefc]/u.test(content))
      throw Error('Incompatible Arabic Questions profile: '+alias);
  }
  return {mode:'preserve-questions',sourceSha256:digest,starts,end,offset:starts[4]-manifest.answerStart,duplicateKeys,bonusCount:manifest.bonusCount};
}
module.exports = {inspectSource};
if (require.main === module) {
  try {
    const {mode,sourceSha256,offset}=inspectSource(fs.readFileSync(process.argv[2]));
    console.log(JSON.stringify({mode,sourceSha256,offset}));
  } catch(e) { console.error(e.message); process.exitCode=1; }
}
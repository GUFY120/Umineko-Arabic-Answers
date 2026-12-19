const fs = require('node:fs');
const path = require('node:path');
const base = path.resolve(__dirname, '..');
const glossary = JSON.parse(fs.readFileSync(path.join(base, 'ep08-terminology.json'), 'utf8'));
const marks = '[\\u064B-\\u065F\\u0670\\u06D6-\\u06ED\\u0640]*';
function termPattern(s) {
  return [...s.normalize('NFKC').replace(/[\p{Mark}\u0640]/gu,'')].map(c=>
    c === ' ' ? '[ \\t]+' : /\p{Script=Arabic}/u.test(c) ? c+marks : c.replace(/[.*+?^$${}()|[\]\\]/g,'\\$&')
  ).join('');
}
// Match both the old spelling and the exact canonical spelling with optional diacritics.
// Do not match a longer word or an intentional elongated exclamation.
const compiled = glossary.rules.map(r=>({...r, match:new RegExp(
  '(?:'+[...new Set([r.canonical,...r.variants].map(termPattern))].sort((a,b)=>b.length-a.length).join('|')+')'+
  '(?![\\p{Script=Arabic}\\p{Mark}])','gu'
)})).sort((a,b)=>b.canonical.length-a.canonical.length);
const rules = {};
const details={};
const counts = {};
const changedAssets = new Set();
function canonicalize(text,origin) {
  if (!/\p{Script=Arabic}/u.test(text)) return text;
  for(const r of compiled) {
    text=text.replace(r.match,(before,offset,original)=>{
      // Avoid matching the middle of an unrelated Arabic word. Standard attached articles
      // and conjunctions/prepositions are deliberately permitted.
      const lead=original.slice(0,offset).match(/[\p{Script=Arabic}\p{Mark}]+$/u)?.[0]||'';
      if(lead && !/^(?:[وفبكل]?|[وف]?[بكل]?|[وف]?[بكل]?ال|[وف]?ال|[وف]?لل)$/u.test(lead.replace(/\p{Mark}/gu,''))) return before;
      if(before===r.canonical) return before;
      rules[r.canonical]=(rules[r.canonical]||0)+1;
      (details[r.canonical]??={})[before]=((details[r.canonical]??={})[before]||0)+1;
      return r.canonical;
    });
  }
  // The same character identifiers use ASCII decimal numbers without a space in the original speaker labels.
  text=text.replace(/شياستر[ \t]*([0-9٠-٩]+)/gu,(before,num)=>{
    const canonical='شياستر'+num.replace(/[٠-٩]/g,c=>String(c.charCodeAt(0)-0x660));
    if(canonical!==before) {rules['شياستر (الرقم)']=(rules['شياستر (الرقم)']||0)+1;(details['شياستر (الرقم)']??={})[before]=((details['شياستر (الرقم)']??={})[before]||0)+1}
    return canonical;
  });
  return text;
}
function walk(x,origin) {
  if(typeof x==='string') return canonicalize(x,origin);
  if(Array.isArray(x)) return x.map(y=>walk(y,origin));
  if(x&&typeof x==='object') return Object.fromEntries(Object.entries(x).map(([k,v])=>[k,walk(v,origin)]));
  return x;
}
function run(write=false) {
  const trans = path.join(base,'translations');
  const filenames = [...fs.readdirSync(trans).filter(x=>/^ep0[5-8]-.*\.json$/.test(x)).map(f=>path.join(trans,f)),
    ...fs.readdirSync(base).filter(x=>/^ep0[5-8]-(?:encyclopedia|alibi-text|credits)\.json$/.test(x)||x==='artwork-text.json').map(f=>path.join(base,f))];
  let blocks=0,files=0,segments=0;
  for(const filename of filenames) {
    const before=JSON.parse(fs.readFileSync(filename,'utf8'));
    const after=walk(before,filename);
    if(JSON.stringify(before)===JSON.stringify(after))continue;
    files++;
    if(filename.endsWith('artwork-text.json')) {
      before.forEach((a,i)=>{if(JSON.stringify(a)!==JSON.stringify(after[i]))changedAssets.add(a.alias)});
    } else if(filename.includes(path.sep+'translations'+path.sep)) {
      for(const [id,v] of Object.entries(before))if(JSON.stringify(v)!==JSON.stringify(after[id])) {blocks++;segments+=v.filter((s,i)=>s!==after[id][i]).length}
    } else if(/-credits\.json$/.test(filename)){
      const n=path.basename(filename).match(/ep0([5-8])/)[1];
      const artwork=JSON.parse(fs.readFileSync(path.join(base,'artwork-text.json'),'utf8'));
      for(const a of artwork)if((a.episode===Number(n)||(n==='5'&&!a.episode))&&/credits-|ep8-production|ep8-narrative/.test(a.style))changedAssets.add(a.alias);
    } else if(filename.endsWith('ep05-alibi-text.json')) {
      for(const a of JSON.parse(fs.readFileSync(path.join(base,'artwork-text.json'),'utf8')))if(a.style==='alibi')changedAssets.add(a.alias);
    }
    if(write)fs.writeFileSync(filename,JSON.stringify(after,null,2)+'\n');
  }
  return {files,blocks,segments,changes:Object.values(rules).reduce((a,b)=>a+b,0),rules,details,changedAssets:[...changedAssets]};
}
if(require.main===module){
  const write=process.argv.includes('--apply');const report=run(write);
  const output=path.join(base,'reports','terminology-'+(write?'applied':'audit')+'.json');
  fs.writeFileSync(output,JSON.stringify(report,null,2)+'\n');
  console.log(JSON.stringify({...report,details:undefined},null,2));
}
module.exports={canonicalize,run};

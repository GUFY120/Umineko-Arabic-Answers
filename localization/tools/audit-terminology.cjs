const fs=require('fs'),p='localization/',tr={},norm=s=>s.normalize('NFKC').replace(/[\p{Mark}\u0640]/gu,'').replace(/[إأآ]/g,'ا').replace(/ى/g,'ي');
for(const f of fs.readdirSync(p+'translations').filter(x=>x.endsWith('.json'))) Object.assign(tr,JSON.parse(fs.readFileSync(p+'translations/'+f,'utf8')));
const src=[5,6,7,8].flatMap(e=>fs.readFileSync(p+'extracted/ep0'+e+'.jsonl','utf8').trim().split(/\r?\n/).map(JSON.parse));
const names=JSON.parse(fs.readFileSync(p+'name-reference.json','utf8'));
const terms=[
['Goldsmith',/\bgoldsmith\b/i,/قولد سميث/],
['Guesthouse',/guest[ -]?house/i,/بيت الضيافة/],
['One-winged eagle',/one[ -‐]winged eagle/i,/نسر(?:ا)? احادي الجناح/],
['Master key',/master keys?/i,/(?:مفتاح|مفاتيح)[^.!?\n]{0,45}رئيس/],
['Witch of Certainty',/witch of certainty/i,/ساحرة الحتمية/],
['Witch of Origins',/witch of origins?/i,/ساحرة النشاة/],
['Witch of Resurrection',/witch of resurrection/i,/ساحرة البعث/],
['Seven Sisters',/seven sisters/i,/اخوات المطهر السبعة|الاخوات السبع|اخوات سبع/],
['Seven Stakes',/seven stakes/i,/اوتاد المطهر السبعة|الاوتاد السبعة/],
['Butterfly Brooch',/butterfly brooch/i,/دبوس.*فراش|دبوس.*ذهبي/],
['Family conference',/family conferences?/i,/مؤتمر|مؤتمري|مؤتمرات/],
['Okonogi',/\bokonogi\b/i,/اوكونوقي/],
['Devil proof',/devil.s proof/i,/دليل الشيطان|برهان الشيطان/],
['Voyager',/voyagers?/i,/رحل|رحالة|الرحال/],
['Senate',/\bsenate\b/i,/المجلس الاعلي/],
['Fukuin',/\bfukuin\b/i,/فوكوين/],
['Epitaph',/\bepitaphs?\b/i,/مرثية|مرثيت/],
['Grimoire',/\bgrimoires?\b/i,/(?:كتاب|كتب) (?:ال)?سحر/],
];
const nameReport=names.map(({name,arabic})=>{
const regex=new RegExp('\\b'+name.replace(/[.*+?^${}()|[\]\\]/g,'\\$&')+'\\b','i');
const hits=src.filter(s=>regex.test(s.text.join(' ')));
const misses=hits.filter(s=>tr[s.id]&&!norm(tr[s.id].join(' ')).includes(norm(arabic))).map(s=>({id:s.id,source:s.text.join(' '),translation:tr[s.id].join(' ')}));
return {name,arabic,mentions:hits.length,misses};
});
const termReport=terms.map(([term,re,ar])=>{const hits=src.filter(s=>re.test(s.text.join(' ')));return {term,sourceBlocks:hits.length,misses:hits.filter(s=>tr[s.id]&&!ar.test(norm(tr[s.id].join(' ')))).map(s=>({id:s.id,translation:tr[s.id].join(' ')}))}});
fs.writeFileSync(p+'reports/name-concordance.json',JSON.stringify(nameReport,null,2)+'\n');
fs.writeFileSync(p+'reports/terminology-concordance.json',JSON.stringify(termReport,null,2)+'\n');
console.log('Name mentions',nameReport.reduce((a,n)=>a+n.mentions,0),'misses',nameReport.reduce((a,n)=>a+n.misses.length,0));
for(const n of nameReport)if(n.misses.length)console.log(n.name,n.misses.map(m=>m.id).join(', '));
for(const t of termReport)console.log(t.term,t.sourceBlocks,t.misses.length,t.misses.slice(0,6).map(m=>m.id).join(', '));

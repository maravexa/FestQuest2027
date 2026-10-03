/* Offline matchup observability: charts first, exact observations on disclosure. */
'use strict';
const M=JSON.parse(document.getElementById('matchup-data').textContent);
const esc=v=>String(v).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const num=v=>v==null?'Unavailable':Number(v).toLocaleString(undefined,{maximumFractionDigits:2});
const pct=v=>v==null?'Unavailable':num(v)+'%';
const interval=o=>o?.ci?`${pct(o.ci[0])}–${pct(o.ci[1])}`:'Unavailable';
const P=M.palettes||{},stats=P.stats||{},elements=P.elements||{};
const decks=Object.fromEntries(M.decks.map(d=>[d.slug,d]));
const aSelect=document.getElementById('deck-a'),bSelect=document.getElementById('deck-b');
const status=document.getElementById('selection-status'),view=document.getElementById('comparison');
let current=null,chartId=0,turnLimit=25,cursorTurn=10,explorer='sp_banked';
const groups=[...new Set(M.decks.map(d=>d.guild))].sort();
for(const select of [aSelect,bSelect])select.innerHTML='<option value="">Choose a deck</option>'+groups.map(g=>`<optgroup label="${esc(g)}">${M.decks.filter(d=>d.guild===g).sort((a,b)=>a.name.localeCompare(b.name)).map(d=>`<option value="${esc(d.slug)}">${esc(d.name)}</option>`).join('')}</optgroup>`).join('');
const sections=[['result','Outcome & tuning leads'],['scaling','Turn-by-turn scaling'],['combat','Combat & economy'],['elements','Element damage'],['keywords','Keyword activity'],['flow','Tempo & reversals'],['seating','Seats & endings'],['cards','Both deck rosters'],['method','Definitions & coverage']];
document.getElementById('page-tree').innerHTML='<ul>'+sections.map(([id,label])=>`<li><button type="button" data-section="${id}">${label}</button></li>`).join('')+'</ul>';
function jump(id){const node=document.getElementById(id);if(node){node.open=true;node.scrollIntoView({block:'start'});node.querySelector('summary')?.focus()}}
document.getElementById('page-tree').onclick=e=>{const button=e.target.closest('[data-section]');if(button)jump(button.dataset.section)};
const section=(id,body,open=true)=>`<details class="report-section" id="${id}" ${open?'open':''}><summary>${sections.find(s=>s[0]===id)[1]}</summary><div class="section-body">${body}</div></details>`;
const table=(heads,rows)=>`<div class="scroll" tabindex="0"><table><thead><tr>${heads.map(h=>`<th scope="col">${h}</th>`).join('')}</tr></thead><tbody>${rows.join('')}</tbody></table></div>`;
const exact=(body,title='Exact values & sample counts')=>`<details class="exact"><summary>${title}</summary>${body}</details>`;
const badge=d=>`<a class="deck-badge ${d.shadow?'shadow-surface':''}" style="background:${d.color};color:${d.contrast}" href="${esc(d.page)}">${esc(d.name)}</a>`;
const legend=()=>`<div class="deck-legend"><span><i class="line-key"></i><b>A</b> ${badge(current.A)}</span><span><i class="line-key b"></i><b>B</b> ${badge(current.B)}</span></div>`;
const empty=text=>`<p class="empty">${text}</p>`;
const tickMax=v=>{if(v<=0)return 1;const p=10**Math.floor(Math.log10(v/4));return 4*p*([1,1.5,2,2.5,3,4,5,6,8,10].find(step=>step>=v/4/p)||10)};
const fmtLabel=s=>String(s).replaceAll('_',' ');
function metricColor(label){
 if(elements[label])return elements[label];
 if(/shield|SHD/i.test(label))return stats.SHD||'#4488ff';
 if(/healing|HP|resistance/i.test(label))return stats.HP||'#22cc22';
 if(/damage|DMG|kills|wipe|volley/i.test(label))return stats.DMG||'#e34848';
 if(/\bSP\b|paid draw|economy/i.test(label))return stats.SP||'#e6b94a';
 if(/speed|SPD/i.test(label))return stats.SPD||'#b05cff';
 return '#68c6e8';
}
function bars(row,color){
 const id='bar-'+(++chartId),max=tickMax(Math.max(row.a.value||0,row.b.value||0)),x=38,w=338;
 const ticks=Array.from({length:5},(_,i)=>i*max/4);
 return `<svg class="paired-bars" viewBox="0 0 460 124" role="img" aria-label="${esc(row.label)}: A ${num(row.a.value)}, B ${num(row.b.value)}; shared zero baseline, ${esc(row.unit)}"><defs><pattern id="${id}" width="7" height="7" patternUnits="userSpaceOnUse"><rect width="7" height="7" fill="${color}"/><path d="M0 0L7 7" stroke="#fff" stroke-width="1" opacity=".7"/></pattern></defs>${ticks.map(t=>`<line class="plot-grid" x1="${x+w*t/max}" x2="${x+w*t/max}" y1="10" y2="87"/><text class="plot-label" x="${x+w*t/max}" y="108" text-anchor="middle">${num(t)}</text>`).join('')}${['a','b'].map((side,i)=>{const val=row[side].value,y=20+i*36;return `<text class="plot-value" x="9" y="${y+17}">${side.toUpperCase()}</text>${val!=null?`<rect x="${x}" y="${y}" width="${w*Math.max(0,val)/max}" height="23" fill="${i?'url(#'+id+')':color}" stroke="#fff" stroke-opacity=".55"/>`:''}<text class="plot-value" x="390" y="${y+17}">${val==null?'—':num(val)}</text>`}).join('')}<line class="plot-axis" x1="${x}" x2="${x}" y1="10" y2="87"/></svg>`;
}
function chartCard(row,options={}){
 const color=options.color||metricColor(row.label);
 return `<article class="chart-card" style="--metric-color:${color}"><h3 class="chart-title">${esc(fmtLabel(row.label))}</h3><p class="muted">${esc(row.unit)}</p>${bars(row,color)}${options.action?`<div class="tuning-actions"><button data-keyword="${esc(row.label)}">Find cards with this keyword</button></div>`:''}</article>`;
}
function compare(rows,options={}){
 if(!rows.length)return empty('These measurements were not retained.');
 return `<div class="chart-grid">${rows.map(r=>chartCard(r,options)).join('')}</div>`+exact(table(['Metric','A mean','B mean','A total / samples','B total / samples'],rows.map(r=>`<tr><th scope="row">${esc(r.label)} · ${esc(r.unit)}</th><td>${num(r.a.value)}</td><td>${num(r.b.value)}</td><td>${num(r.a.total)} / ${num(r.a.samples)}</td><td>${num(r.b.total)} / ${num(r.b.samples)}</td></tr>`)));
}

const coreMetrics=['board_dmg','board_shd','board_hp','bodies','face_hp','damage_dealt_cumulative'];
const names={board_dmg:'Board DMG',board_shd:'Board SHD',board_hp:'Board HP',board_max_hp:'Board max HP',board_spd:'Board SPD',bodies:'Bodies on board',face_hp:'Face HP',face_max_hp:'Maximum face HP',damage_dealt_cumulative:'Damage dealt · cumulative',sp_banked:'SP banked',sp_available:'Active-side SP available',sp_received_cumulative:'SP received · cumulative',cards_played_cumulative:'Cards played · cumulative',creatures_played_cumulative:'Creatures played · cumulative',specials_played_cumulative:'Specials played · cumulative',samples:'Games still observed',attack_stance:'Bodies in ATTACK stance',hand_size:'Hand size',deck_size:'Cards left in deck',graveyard_size:'Graveyard size'};
function seriesName(key){if(names[key])return names[key];const [prefix,tail]=key.split('.');const element=Object.keys(elements)[Number(tail)];return fmtLabel(prefix)+' · '+(/pips/.test(prefix)?element||tail:fmtLabel(tail||''))}
function seriesColor(key){const [prefix,tail]=key.split('.');if(/pips/.test(prefix))return Object.values(elements)[Number(tail)]||'#68c6e8';return metricColor(seriesName(key))}
function pairSeries(){
 const p=current.p,raw=M.trajectories?.[p.scaling_key];
 if(raw){return {scope:'pair',metrics:Object.fromEntries(Object.entries(raw).map(([key,s])=>[key,p.scaling_reversed?{a:s.b,b:s.a}:s]))}}
 const A=current.A.deck_scaling||{},B=current.B.deck_scaling||{};
 return {scope:'deck',metrics:Object.fromEntries([...new Set([...Object.keys(A),...Object.keys(B)])].map(k=>[k,{a:A[k]||[],b:B[k]||[]}]))};
}
function timeChart(key){
 const series=current.scaling.metrics[key];if(!series)return empty(`${esc(seriesName(key))} was not retained.`);
 const color=seriesColor(key),X=44,Y=18,W=386,H=164;
 const visible=Object.fromEntries(['a','b'].map(s=>[s,series[s].filter(p=>p[0]<=turnLimit)]));
 const all=[...visible.a,...visible.b];if(!all.length)return empty('No samples in this turn range.');
 const max=tickMax(Math.max(...all.map(p=>p[1]))),x=t=>X+(t-1)*W/Math.max(1,turnLimit-1),y=v=>Y+H*(1-v/max);
 const path=points=>points.map((p,i)=>`${i&&p[0]===points[i-1][0]+1?'L':'M'}${x(p[0])},${y(p[1])}`).join(' ');
 const ticks=[1,...[5,10,15,20,25,30,40,50,60,80,100].filter(t=>t<=turnLimit)];
 const thinAt=Math.min(...['a','b'].map(s=>{const initial=series[s][0]?.[3]||0;return series[s].find(p=>initial&&p[3]<initial*.1)?.[0]||Infinity}));
 const rows=[...new Set([...series.a,...series.b].map(p=>p[0]))].filter(t=>t<=turnLimit).sort((a,b)=>a-b);
 return `<article class="chart-card time-chart" data-metric="${esc(key)}" style="--metric-color:${color}"><h3 class="chart-title">${esc(seriesName(key))}</h3><p class="muted">${key==='samples'?'Sample coverage':'Mean at the start of each absolute game turn'}</p><svg viewBox="0 0 460 222" class="scaling-plot" role="img" aria-label="${esc(seriesName(key))} by turn. A solid; B dashed. Shared axes.">${thinAt<=turnLimit?`<rect x="${x(thinAt)}" y="${Y}" width="${x(turnLimit)-x(thinAt)}" height="${H}" fill="#e6b94a" opacity=".09"/>`:''}${[0,.25,.5,.75,1].map(f=>`<line class="plot-grid" x1="${X}" x2="${X+W}" y1="${y(f*max)}" y2="${y(f*max)}"/><text class="plot-label" x="${X-7}" y="${y(f*max)+4}" text-anchor="end">${num(f*max)}</text>`).join('')}${ticks.map(t=>`<text class="plot-label" x="${x(t)}" y="203" text-anchor="middle">${t}</text>`).join('')}<text class="plot-label" x="240" y="220" text-anchor="middle">Absolute game turn</text>${['a','b'].map((side,i)=>`<path class="series-halo ${i?'series-b':''}" d="${path(visible[side])}"/><path class="series-path ${i?'series-b':''}" d="${path(visible[side])}" stroke="${color}"/>`).join('')}<line class="plot-cursor" x1="${x(cursorTurn)}" x2="${x(cursorTurn)}" y1="${Y}" y2="${Y+H}"/></svg><div class="series-readout"></div><p class="plot-note">${thinAt<=turnLimit?'Shaded tail: at least one side has fewer than 10% of its initial samples.':'A solid / B dashed. Hover a chart or move the shared turn cursor.'}</p>${exact(table(['Turn','A mean ± SD','B mean ± SD','A n','B n'],rows.map(t=>{const a=series.a.find(p=>p[0]===t),b=series.b.find(p=>p[0]===t);return `<tr><th scope="row">${t}</th><td>${a?num(a[1])+' ± '+num(a[2]):'Unavailable'}</td><td>${b?num(b[1])+' ± '+num(b[2]):'Unavailable'}</td><td>${num(a?.[3])}</td><td>${num(b?.[3])}</td></tr>`})))}</article>`;
}
function scalingBody(){
 const keys=Object.keys(current.scaling.metrics);
 if(!keys.length)return empty('No turn-by-turn telemetry is available for this report.');
 if(!keys.includes(explorer))explorer=keys[0];
 const maxTurn=Math.max(...Object.values(current.scaling.metrics).flatMap(s=>[...(s.a||[]),...(s.b||[])]).map(p=>p[0]));
 current.maxTurn=maxTurn;turnLimit=Math.min(turnLimit,maxTurn);cursorTurn=Math.min(cursorTurn,turnLimit);
 const note=current.scaling.scope==='pair'?'Measured in this matchup · both seating orders combined':'Deck-wide context only · averaged across all opponents, not this matchup';
 return `<p class="scope-note ${current.scaling.scope==='pair'?'':'caution'}">${note}. Curves include only games still running at each turn. Late increases can reflect which games survived; they are not guaranteed within-game growth.</p>${legend()}<div class="chart-controls"><label>View through turn <select id="turn-range">${[...new Set([10,25,maxTurn])].sort((a,b)=>a-b).map(t=>`<option value="${t}" ${t===turnLimit?'selected':''}>${t===maxTurn?'Full match ('+t+')':t}</option>`).join('')}</select></label><label for="turn-cursor">Inspect turn <output id="cursor-label">${cursorTurn}</output><input id="turn-cursor" type="range" min="1" max="${turnLimit}" value="${cursorTurn}"></label></div><div class="chart-grid" id="core-scaling">${coreMetrics.map(timeChart).join('')}</div><h3>Explore economy, elements, and keyword timing</h3><p class="explain">Compare when resources accumulate and when mechanics begin firing. Pair this with the keyword and card sections below.</p><div class="chart-controls"><label for="metric-select">Metric <select id="metric-select">${keys.map(k=>`<option value="${esc(k)}" ${k===explorer?'selected':''}>${esc(seriesName(k))}</option>`).join('')}</select></label></div><div class="chart-grid" id="extra-scaling">${timeChart(explorer)}${current.scaling.metrics.samples&&explorer!=='samples'?timeChart('samples'):''}</div>`;
}
function updateCursor(){
 document.getElementById('cursor-label').textContent=cursorTurn;document.getElementById('turn-cursor').value=cursorTurn;
 document.querySelectorAll('.time-chart').forEach(card=>{const series=current.scaling.metrics[card.dataset.metric];const x=44+386*(cursorTurn-1)/Math.max(1,turnLimit-1);const line=card.querySelector('.plot-cursor');line.setAttribute('x1',x);line.setAttribute('x2',x);card.querySelector('.series-readout').innerHTML=['a','b'].map(s=>{const point=series[s].find(p=>p[0]===cursorTurn);return `<span>${s.toUpperCase()} · turn ${cursorTurn}<br><b>${num(point?.[1])}</b><small>${point?'SD '+num(point[2])+' · n='+num(point[3]):'No recorded sample'}</small></span>`}).join('')});
}
function bindScaling(){
 const slider=document.getElementById('turn-cursor');if(!slider)return;
 slider.oninput=()=>{cursorTurn=Number(slider.value);updateCursor()};
 document.getElementById('turn-range').onchange=e=>{turnLimit=Number(e.target.value);document.querySelector('#scaling .section-body').innerHTML=scalingBody();bindScaling()};
 document.getElementById('metric-select').onchange=e=>{explorer=e.target.value;document.getElementById('extra-scaling').innerHTML=timeChart(explorer)+(current.scaling.metrics.samples&&explorer!=='samples'?timeChart('samples'):'');bindPlots();updateCursor()};
 bindPlots();updateCursor();
}
function bindPlots(){document.querySelectorAll('.scaling-plot').forEach(svg=>{svg.onpointermove=e=>{if(e.pointerType==='touch')return;const r=svg.getBoundingClientRect(),x=(e.clientX-r.left)*460/r.width;cursorTurn=Math.max(1,Math.min(turnLimit,Math.round(1+(x-44)/386*(turnLimit-1))));updateCursor()}})}

function statText(text){return esc(text||'').replace(/([+-]?\d+\s*)?\b(HP|DMG|SHD|SPD|SP)\b/gi,(match,_amount,stat)=>`<span class="stat-token" style="--stat-color:${stats[stat.toUpperCase()]||'#fff'}">${match}</span>`)}
function ability(a){
 const slot=String(a.slot||'PASSIVE').toLowerCase(),mods=(a.modifiers||[]).map(m=>`<span class="modifier-chip" style="--stat-color:${m.color}">${m.value>0?'+':''}${m.value} ${esc(m.label)}</span>`).join('');
 return `<section class="ability-section ${slot==='attack'?'atk':slot==='defense'?'def':slot}"><div class="ability-heading"><span class="ability-slot">${slot==='attack'?'ATK':slot==='defense'?'DEF':esc(slot.toUpperCase())}</span><span class="ability-name">${esc(a.name||'')}</span>${a.element_name&&['attack','defense'].includes(slot)?`<span class="element-chip" style="color:${a.element_color}">${esc(a.element_name)}</span>`:''}</div>${window.ReportUI.elementPips(a)}${a.desc?`<p class="ability-description">${statText(a.desc)}</p>`:''}${a.keyword?`<span class="keyword-chip">${esc(fmtLabel(a.keyword))}</span>`:''}${mods?`<div class="ability-modifiers">${mods}</div>`:''}</section>`;
}
function cardTile(c){return `<article class="card-tile" data-card="${esc(c.id)}" data-copies="${c.count}" style="--rarity:${c.rarity_color}"><h3>${c.count}× ${esc(c.name)}</h3><div class="card-identity">${esc(c.rarity)} · ${esc(c.cls)}${c.subclass?' · '+esc(c.subclass):''}</div><div class="base-stats">${[['HP',c.hp],['DMG',c.atk],['SHD',c.def],['SPD',c.speed]].map(([s,v])=>`<span style="color:${stats[s]}">${s} ${num(v)}</span>`).join('')}</div>${c.art?`<img class="card-art" src="${esc(c.art)}" alt="${esc(c.name)} card art" loading="lazy">`:`<div class="fallback">${esc(c.name)} · no local art</div>`}<div class="card-keywords"><b>Keywords</b>${(c.keywords||[]).map(k=>`<span class="keyword-chip">${esc(fmtLabel(k))}</span>`).join('')||'—'}</div><div class="card-abilities">${(c.display_abilities||c.abilities||[]).map(ability).join('')||'<p class="muted">No ability text.</p>'}</div></article>`}
function rosterBody(){return `<p class="explain">Inspect the authored stats, elements, modifiers, and rules behind a signal. Search applies to both decks; copy counts are preserved.</p><div class="roster-controls"><label for="card-search">Find a card or mechanic</label><input id="card-search" type="search" placeholder="Name, keyword, or ability text"><label for="card-type">Type</label><select id="card-type"><option value="">All types</option>${['ICON','MINION','GEAR','SPECIAL'].map(k=>`<option>${k}</option>`).join('')}</select><button id="clear-cards" type="button">Clear filters</button></div><div class="roster-columns">${['a','b'].map(s=>`<div class="roster-column"><div class="roster-heading"><h3>${s.toUpperCase()} · ${badge(s==='a'?current.A:current.B)}</h3><div class="roster-count" id="count-${s}" role="status"></div></div><div class="card-grid" id="cards-${s}"></div></div>`).join('')}</div>`}
function drawCards(){
 const q=document.getElementById('card-search').value.toLowerCase().replaceAll('_',' '),type=document.getElementById('card-type').value;
 for(const [s,d] of [['a',current.A],['b',current.B]]){const cards=(d.roster||[]).filter(c=>(!type||c.cls===type)&&(!q||JSON.stringify([c.name,c.keywords,c.display_abilities||c.abilities]).toLowerCase().replaceAll('_',' ').includes(q)));document.getElementById('cards-'+s).innerHTML=cards.map(cardTile).join('')||empty('No cards match this filter.');document.getElementById('count-'+s).textContent=`${cards.reduce((n,c)=>n+c.count,0)} of ${d.size} cards · ${cards.length} distinct entries`;}
}

function render(){
 const params=new URLSearchParams(location.hash.slice(1));let a=params.get('a'),b=params.get('b');
 if(!location.hash)[a,b]=Object.keys(M.pairs).find(k=>{const [x,y]=k.split(':');return x!==y})?.split(':')||Object.keys(M.pairs)[0]?.split(':')||[];
 aSelect.value=decks[a]?a:'';bSelect.value=decks[b]?b:'';const p=M.pairs[a+':'+b];
 if(!decks[a]||!decks[b]||!p){status.textContent='Choose both decks to compare. This link does not identify an available matchup.';view.replaceChildren();document.getElementById('swap').disabled=true;return}
 current={A:decks[a],B:decks[b],p};current.scaling=pairSeries();const {A,B}=current;
 document.getElementById('swap').disabled=false;status.textContent=`${A.name} versus ${B.name}${p.mirror?' · Mirror: A=P1, B=P2':''}`;document.title=`${A.name} vs ${B.name} · Matchup observatory`;
 const tiles=[['Games',num(p.a.games)],['A wins',pct(p.a.win)],['B wins',pct(p.b.win)],['Timeouts',num(p.a.timeouts)],['Mean duration',num(p.mean_turns)+' turns']];
 const outcomeRows=[{...A,label:'A · '+A.name,value:p.a.win,ci:p.a.ci},{...B,label:'B · '+B.name,value:p.b.win,ci:p.b.ci}].filter(r=>r.value!=null);
 let html=section('result',`<p class="scope-label">Measured head-to-head</p>${legend()}${p.mirror?'<p class="scope-note">One mirror population. A and B denote seats of the same deck, not distinct deck strengths.</p>':''}<div class="summary-grid">${tiles.map(([label,v])=>`<div class="tile">${label}<strong>${v}</strong></div>`).join('')}</div>${ReportUI.renderChart({title:'Win rate and 95% Wilson interval · decided games only',type:'interval',rows:outcomeRows})}<div class="outcome-strip" aria-label="${p.a.wins} A wins, ${p.b.wins} B wins, ${p.a.timeouts} timeouts">${[[p.a.wins,A.color],[p.b.wins,B.color],[p.a.timeouts,'#7e8c9c']].map(([v,c])=>`<i style="width:${100*v/Math.max(1,p.a.games)}%;background:${c}"></i>`).join('')}</div><p class="muted">A ${num(p.a.wins)} wins · B ${num(p.b.wins)} wins · ${num(p.a.timeouts)} timeouts. Overall deck win rates across other opponents: A ${pct(A.win)}, B ${pct(B.win)}.</p><h3>Where to investigate</h3><p class="explain">Observed asymmetries suggest tests, not proven causes. More damage or keyword use can be a consequence of winning. Check timing and card rules before changing a lever.</p><div class="signal-grid">${(p.signals||[]).map(s=>`<article class="signal-card"><span class="scope-label">${esc(s.category)}</span><h3>${esc(s.label)}</h3><div class="signal-value">A ${num(s.a)} · B ${num(s.b)}</div><p class="muted">${esc(s.unit)}</p><p>${esc(s.question)}</p><div class="tuning-actions"><button data-investigate="${esc(s.metric)}">Inspect scaling</button><button data-keyword="${esc(s.search)}">Inspect relevant cards</button></div></article>`).join('')||'<p class="muted">No substantial recorded asymmetry to highlight. Inspect the charts below.</p>'}</div>`);
 html+=section('scaling',scalingBody());
 html+=section('combat',`<p class="scope-label">Measured head-to-head · totals divided by games</p>${legend()}<p class="explain">Each adjacent A/B pair shares a zero baseline and scale. Different metrics have independent units and axes. Resource and combat averages include timeouts.</p>${compare(p.combat)}`);
 const damage=p.breakdowns.find(g=>g.label==='Damage by element'),keywords=p.breakdowns.find(g=>g.label==='Keyword fires'),gear=p.breakdowns.find(g=>g.label==='Gear equipped');
 html+=section('elements',`<p class="scope-label">Measured head-to-head · damage per game</p>${legend()}<p class="explain">Each element uses its authored color. Solid bars are A; hatched bars are B. Outlines preserve visibility for Poison and other dark elements.</p>${compare(damage?.rows||[])}`);
 const kwRows=[...(keywords?.rows||[])].sort((a,b)=>Math.max(b.a.value||0,b.b.value||0)-Math.max(a.a.value||0,a.b.value||0));
 html+=section('keywords',`${legend()}<p class="explain">Resolved fires per game, ordered by activity. The eight most active keywords are shown first. Use the scaling explorer for cumulative fires and active carriers. Find the corresponding rules in both rosters.</p>${compare(kwRows.slice(0,8),{action:true})}${kwRows.length>8?exact(compare(kwRows.slice(8),{action:true}),`Show ${kwRows.length-8} more keyword charts`):''}${gear?.rows.length?'<h3>Gear equipped per game</h3>'+compare(gear.rows):''}`);
 html+=section('flow',`${legend()}<p class="explain">Decided games only. Comeback wins are a share of each side’s wins. Attack occupancy is the mean per-game share of occupied-board bodies in ATTACK stance.</p>${compare(p.flow)}<h3>Shared match tempo</h3><div class="summary-grid">${p.texture.map(r=>`<div class="tile">${esc(r.label)}<strong>${num(r.value)}</strong><small>${esc(r.unit)}</small></div>`).join('')}</div>`);
 const seats=p.seats.filter(s=>s.win!=null).map(s=>({label:s.label,value:s.win,ci:s.ci,color:A.shadow?'#ddd':A.color}));
 html+=section('seating',`<div class="chart-grid"><article class="chart-card">${ReportUI.renderChart({title:'A win rate by seating · 95% CI',type:'interval',rows:seats})}${exact(table(['Seat','Wins','Losses','Timeouts','95% CI'],p.seats.map(s=>`<tr><th scope="row">${esc(s.label)}</th><td>${num(s.wins)}</td><td>${num(s.losses)}</td><td>${num(s.timeouts)}</td><td>${interval(s)}</td></tr>`)))}</article><article class="chart-card"><h3>First-move advantage</h3><p class="signal-value">${pct(p.first_mover?.win)}</p><p>First-mover win rate · 95% CI ${interval(p.first_mover)}</p><p class="muted">P1 is not necessarily first mover. This aggregate cannot identify either individual deck’s win rate conditional on going first.</p></article></div><h3>How games end</h3>${p.endings?ReportUI.renderChart({title:'Games by terminal cause',type:'bar',rows:p.endings.map(r=>({label:fmtLabel(r.label),value:r.total,color:'#68c6e8'}))}):empty('Ending causes were not retained.')}`,false);
 html+=section('cards',rosterBody());
 html+=section('method',`<div class="method"><p>Win rates exclude timeouts. Combat rates include all games. SP banked is divided by recorded completed turn ends. Flow excludes timeouts. Both seating orders contribute once; mirrors contribute one population.</p><p>Final lead gained is the eventual winner’s last uninterrupted positive run on 2×DMG + HP + SHD + 3×bodies + 0.5×face HP. It does not prove inevitability. A comeback recovers a deficit of at least 25 on that score. A volley uses 2+ Specials in a turn; a wipe volley also records 3+ enemy deaths.</p><p>Turn curves are survivor-conditioned means. SD describes sample variation, not a confidence interval. Histograms were not retained per pair, so no percentile bands are claimed. Cumulative counters can fall as the surviving population changes. Instantaneous board stats describe the board at the start of the turn, not printed card totals or damage actually delivered.</p><p>Color encodes the metric or element. Solid A and dashed/hatched B distinguish decks even within one guild. Card borders encode rarity; ability borders encode attack/defense and modifiers retain their stat colors.</p>${exact(table(['Sweep setting','Value'],Object.entries(M.meta).map(([k,v])=>`<tr><th scope="row">${esc(fmtLabel(k))}</th><td>${esc(v==null?'Unavailable':typeof v==='object'?JSON.stringify(v):v)}</td></tr>`)),'Sweep provenance and rules')}</div>`,false);
 view.innerHTML=html;
 document.querySelector('#result .section-body').insertAdjacentHTML('beforeend',exact(table(
  ['Side','Wins','Losses','Decided games','95% win-rate CI','Mean final HP (all games)'],
  ['a','b'].map((s,i)=>`<tr><th scope="row">${s.toUpperCase()}</th><td>${num(p[s].wins)}</td><td>${num(p[s].losses)}</td><td>${num(p[s].decided)}</td><td>${interval(p[s])}</td><td>${num(p.hp[i])}</td></tr>`)
 )+`<p>Mean final HP margin, A − B: ${num(p.hp_margin)}.</p>`,'Exact outcome and final-HP statistics'));
 bindScaling();drawCards();
 document.getElementById('card-search').oninput=drawCards;document.getElementById('card-type').onchange=drawCards;document.getElementById('clear-cards').onclick=()=>{document.getElementById('card-search').value='';document.getElementById('card-type').value='';drawCards()};
 ReportUI.enhanceFullscreen();
}
view.addEventListener('click',e=>{const cardButton=e.target.closest('[data-keyword]'),plotButton=e.target.closest('[data-investigate]');if(cardButton){document.getElementById('card-search').value=cardButton.dataset.keyword;document.getElementById('card-type').value='';drawCards();jump('cards')}if(plotButton){explorer=plotButton.dataset.investigate;document.querySelector('#scaling .section-body').innerHTML=scalingBody();bindScaling();jump('scaling')}});
function selectPair(){location.hash=new URLSearchParams({a:aSelect.value,b:bSelect.value}).toString()}
aSelect.addEventListener('change',selectPair);bSelect.addEventListener('change',selectPair);
document.getElementById('swap').onclick=()=>{const a=aSelect.value;aSelect.value=bSelect.value;bSelect.value=a;selectPair()};
addEventListener('hashchange',render);render();

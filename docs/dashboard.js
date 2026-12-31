'use strict';
const byId = id => document.getElementById(id);
const fmt = (n, d=2) => Number(n).toLocaleString('pt-BR',{maximumFractionDigits:d});
const labels = {'session-bench':'Sessão','generation-compare':'Comparação do decoder','attention-check':'Atenção','ffn-check':'FFN','test':'Testes Rust','build':'Build','cuda-check':'CUDA / CPU','prefill-check':'Prefill','test-suite':'Suíte'};
function parse(text) {
  const [head, metrics=''] = text.split('Metrics:');
  return {meta:Object.fromEntries(head.split(/\r?\n/).filter(l=>/^[a-z_]+=/.test(l)).map(l=>{const i=l.indexOf('=');return [l.slice(0,i),l.slice(i+1)]})),metrics};
}
function bars(id, names, values, unit) {
  const box=byId(id); box.replaceChildren();
  const max=Math.max(...values,0.000001);
  names.forEach((name,i)=>{
    const row=document.createElement('div');row.className='bar-row';
    const label=document.createElement('div');label.className='bar-label';
    const n=document.createElement('span');n.textContent=name;
    const v=document.createElement('strong');v.textContent=fmt(values[i],3)+' '+unit;
    label.append(n,v);
    const track=document.createElement('div');track.className='track';track.setAttribute('aria-hidden','true');
    const fill=document.createElement('div');fill.className='fill'+(i===0?' base':'');fill.style.width=(values[i]/max*100)+'%';
    track.append(fill);row.append(label,track);box.append(row);
  });
}
function runLink(file) {return 'runs/'+encodeURIComponent(file)}
function dateText(r) {
  const d=new Date(r.started||r.recorded_at);
  return Number.isNaN(d.getTime())?'Data indisponível':new Intl.DateTimeFormat('pt-BR',{dateStyle:'short',timeStyle:'short',timeZone:'America/Sao_Paulo'}).format(d);
}
function renderRuns(runs) {
  const task=byId('task-filter').value, version=byId('version-filter').value;
  const filtered=runs.filter(r=>(!task||r.task===task)&&(!version||r.version===version));
  const body=byId('run-body');body.replaceChildren();
  for(const r of filtered) {
    const tr=document.createElement('tr');
    for(const val of [dateText(r),r.version||'—',labels[r.task]||r.task]) {const td=document.createElement('td');td.textContent=val;tr.append(td)}
    const td=document.createElement('td'),badge=document.createElement('span');
    badge.className='status '+(r.exit_code===0?'ok':r.exit_code==null?'unknown':'fail');
    badge.textContent=r.exit_code===0?'Concluído':r.exit_code==null?'Sem código':'Código '+r.exit_code;
    td.append(badge);tr.append(td);
    const linkcell=document.createElement('td'),a=document.createElement('a');a.href=runLink(r.file);a.textContent='Abrir log';linkcell.append(a);tr.append(linkcell);body.append(tr);
  }
  byId('run-count').textContent=filtered.length+' de '+runs.length+' rodadas';
}
function linkTo(id,r){if(r){byId(id).href=runLink(r.file);byId(id).hidden=false}}
async function load(){
  const response=await fetch('runs/index.json',{cache:'no-store'});if(!response.ok)throw Error('Índice indisponível');
  const raw=await response.json();if(!Array.isArray(raw))throw Error('Índice inválido');
  const runs=raw.filter(r=>r&&typeof r.file==='string'&&/^[A-Za-z0-9_-]+\.txt$/.test(r.file));
  for(const [id,values] of [['task-filter',[...new Set(runs.map(r=>r.task))]],['version-filter',[...new Set(runs.map(r=>r.version))]]]){
    for(const value of values.filter(Boolean)){const o=document.createElement('option');o.value=value;o.textContent=id==='task-filter'?(labels[value]||value):value;byId(id).append(o)}
  }
  for(const id of ['task-filter','version-filter'])byId(id).addEventListener('change',()=>renderRuns(runs));
  renderRuns(runs);
  if(runs[0]){byId('latest-version').textContent=runs[0].version||'—';byId('latest-date').textContent=dateText(runs[0])}
  const latest=task=>runs.find(r=>r.task===task);
  const read=async r=>{if(!r)return null;const res=await fetch(runLink(r.file));return res.ok?parse(await res.text()):null};
  const comparison=latest('generation-compare'), attention=latest('attention-check'), ffn=latest('ffn-check');
  const [c,a,f]=await Promise.all([read(comparison),read(attention),read(ffn)]);
  linkTo('compare-link',comparison);linkTo('attention-link',attention);linkTo('ffn-link',ffn);
  if(c){
    const speed=c.metrics.match(/Decode tokens\/s convencional ([\d.]+) \| residente ([\d.]+)/i);
    const pre=c.metrics.match(/Prefill convencional ([\d.]+) s \| residente ([\d.]+)/i);
    const dec=c.metrics.match(/Decode convencional ([\d.]+) s \| residente ([\d.]+)/i);
    const l2=c.metrics.match(/maior L2: ([\d.]+)/i),top=c.metrics.match(/Top1 iguais: (\d+\/\d+)/i);
    if(speed){bars('speed-chart',['Convencional','Residente'],speed.slice(1).map(Number),'tok/s');const gain=(Number(speed[2])/Number(speed[1])-1)*100;byId('speed-gain').textContent=(gain>=0?'+':'')+fmt(gain,1)+'%'}
    if(pre)bars('prefill-chart',['Convencional','Residente'],pre.slice(1).map(Number),'s');
    if(dec)bars('decode-chart',['Convencional','Residente'],dec.slice(1).map(Number),'s');
    if(l2)byId('l2-value').textContent=fmt(l2[1],8);
    if(top)byId('top-value').textContent=top[1];
    byId('compare-status').textContent=c.meta.exit_code==='0'?'Concluído':'Reprovado · código '+(c.meta.exit_code||'—');
    byId('compare-status').className='status '+(c.meta.exit_code==='0'?'ok':'fail');
    byId('compare-date').textContent=dateText(comparison)+' · v'+comparison.version;
  }
  for(const [data,r,id] of [[a,attention,'attention-result'],[f,ffn,'ffn-result']]){
    if(!data)continue;
    const vals=[...data.metrics.matchAll(/erro L2(?: relativo)? ([\d.]+)/gi)].map(m=>Number(m[1]));
    const scope='camada '+(data.meta.requested_layer??'—')+' · lote '+(data.meta.requested_batch??'—');
    byId(id).textContent=(vals.length?'L2 máx. '+fmt(Math.max(...vals),8)+' · ':'')+scope+' · '+dateText(r)+' · '+(data.meta.exit_code==='0'?'código 0':'código '+data.meta.exit_code);
  }
  byId('load-status').hidden=true;
}
load().catch(()=>{byId('load-status').textContent='Não foi possível carregar os dados recentes. Consulte o índice e os relatórios abaixo.'});

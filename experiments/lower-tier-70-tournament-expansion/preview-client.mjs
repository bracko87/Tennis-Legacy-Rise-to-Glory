import {months,seasonEvents,eventName,timeline,dateLabel,weekRange} from './preview-model.mjs';
const $=id=>document.getElementById(id);
const e=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const money=n=>new Intl.NumberFormat('en-US',{style:'currency',currency:'USD',maximumFractionDigits:0}).format(n);
const countries=new Intl.DisplayNames(['en'],{type:'region'});
const country=t=>countries.of(t.country_code)||t.country_code;
const cap=s=>s[0].toUpperCase()+s.slice(1);
const flag=code=>[...code].map(c=>String.fromCodePoint(127397+c.charCodeAt(0))).join('');
let manifest,snapshot,month=0;
const season=()=>Number($('season').value), world=()=>$('world').value;
function renderCalendar(){
  const all=seasonEvents(manifest,season());
  const q=$('search').value.toLowerCase().trim(), tier=$('tier').value;
  const events=all.filter(t=>(!month||t.calendar_month===month)&&(!tier||t.category_code===tier)&&(!q||[t.city,country(t),t.country_code,eventName(t)].some(v=>v.toLowerCase().includes(q))));
  $('heading').textContent='Tournament Calendar · Season '+season();
  $('world-chip').textContent=world()+' Singles';
  $('summary-label').textContent=month?months[month-1]:'Full season';
  $('summary').textContent=events.length+' tournaments shown';
  $('season-total').textContent=all.length+' new tournaments this season · '+world()+' · '+all.filter(t=>t.category_code==='futures_15').length+' Futures 15 / '+all.filter(t=>t.category_code==='futures_25').length+' Futures 25 / '+all.filter(t=>t.category_code==='challenger_50').length+' Challenger 50';
  $('months').innerHTML=['All',...months].map((m,i)=>'<button role="tab" aria-selected="'+(month===i)+'" class="tlg-tournament-month-tab '+(month===i?'tlg-tournament-month-tab-active':'')+'" data-month="'+i+'">'+m+'</button>').join('');
  $('weeks').innerHTML=[...new Set(events.map(t=>t.season_week))].map(w=>{
    const week=events.filter(t=>t.season_week===w);
    return '<section class="tlg-tournament-week"><header class="tlg-tournament-week-head"><div><span>Season week '+w+'</span><h5>'+weekRange(w)+'</h5></div><strong>'+week.length+' entries</strong></header><div class="tlg-tournament-week-list"><div class="tlg-tournament-row tlg-tournament-row-head"><span>Tournament</span><span>Location</span><span>Category</span><span>Surface</span><span>Draw / Points</span><span>Status</span></div>'+week.map(t=>{
      const c=snapshot.tiers[t.category_code];
      return '<button class="tlg-tournament-row tlg-tournament-row-link" data-event="'+e(t.slug)+'"><div class="tlg-tournament-name-cell"><strong>'+e(eventName(t))+'</strong><span class="tlg-tournament-phase-chip">Tournament week</span></div><div class="tlg-tournament-location-cell"><span class="flag" aria-hidden="true">'+flag(t.country_code)+'</span><div><strong>'+e(t.city)+'</strong><small>'+e(country(t))+'</small></div></div><div><span class="tlg-tournament-category-chip">'+e(c.label)+'</span></div><div class="tlg-tournament-surface-cell"><strong>'+cap(t.surface)+'</strong><small>'+cap(t.environment)+'</small></div><div class="tlg-tournament-draw-cell"><strong>Main draw '+c.draw+'</strong><small>Qualifying '+c.qualifying+' · '+c.points+' pts</small></div><div class="tlg-tournament-status-cell"><span class="tlg-status-chip tournament applications_not_open">Scheduled</span><span class="tlg-status-chip player not_applied">Not applied</span></div></button>';
    }).join('')+'</div></section>';
  }).join('')||'<div class="tlg-tournament-week-empty">No expansion events match these filters.</div>';
}
function showDetails(t){
  const c=snapshot.tiers[t.category_code], dates=timeline(t,season(),world(),manifest,snapshot);
  $('details').innerHTML='<button id="back" class="tlg-detail-back-link">← Back to tournament calendar</button><div class="tlg-detail-hero"><div class="tlg-detail-surface-card '+t.surface+'"><div class="tlg-detail-surface-copy"><strong>'+cap(t.surface)+'</strong><span>'+cap(t.environment)+'</span></div></div><div class="tlg-detail-hero-copy"><span class="tlg-tournament-category-chip">'+e(c.label)+'</span><h1>'+e(eventName(t))+'</h1><p>'+flag(t.country_code)+' '+e(t.city)+', '+e(country(t))+' · '+world()+' Singles · Season '+season()+' · Week '+t.season_week+'</p><p>'+weekRange(t.season_week)+'</p><p><strong>'+money(c.pool)+'</strong> announced prize pool · '+c.points+' winner points</p></div><div class="tlg-detail-logo-slot"><span>'+e(t.city.slice(0,2).toUpperCase())+'</span><small>Logo pending</small></div></div><div class="tlg-detail-panel"><h3>Registration</h3><div class="tlg-detail-application-grid">'+[['Main draw',c.draw],['Qualifying capacity',c.qualifying],['Qualifier slots',c.qualifiers],['Direct entry',c.draw-c.qualifiers]].map(([l,v])=>'<article><span>'+l+'</span><strong>'+v+'</strong></article>').join('')+'</div><p class="demo-note">Projected entry windows using the current game rules and frozen calendar wave configuration. Eligibility is ranking-based at allocation; no actual player applications are submitted.</p><div class="registration-list">'+[['Applications open',dates.open],['Normal deadline / allocation',dates.close],['Late entry opens',dates.lateOpen],['Late entry closes',dates.lateClose],['Draw publication',dates.draw],['Tournament starts',dates.start]].map(([l,v])=>'<div><span>'+l+'</span><strong>'+dateLabel(v)+'</strong></div>').join('')+'</div></div><div class="tlg-detail-panel"><h3>Prize money and rewards</h3><p class="demo-note">Existing '+e(c.label)+' payout template · USD per player</p><div class="tlg-detail-rewards-table"><div class="tlg-detail-rewards-row tlg-detail-rewards-head"><span>Round</span><span>Finishers</span><span>Prize per player</span></div>'+c.payouts.map(p=>'<div class="tlg-detail-rewards-row"><strong>'+e(p.label)+'</strong><span>'+p.count+'</span><span>'+money(p.amount)+'</span></div>').join('')+'</div></div>';
  $('calendar').hidden=true;$('details').hidden=false;window.scrollTo(0,0);$('back').focus();
}
function showSession(active){$('login').hidden=active;$('app').hidden=!active;$('logout').hidden=!active;if(active){$('details').hidden=true;$('calendar').hidden=false;renderCalendar();}}
function start(){
  $('login-button').onclick=()=>{sessionStorage.setItem('expansion70-demo','1');showSession(true)};
  $('logout').onclick=()=>{sessionStorage.removeItem('expansion70-demo');showSession(false)};
  for(const id of ['season','world','tier']) $(id).onchange=renderCalendar;
  $('search').oninput=renderCalendar;
  $('clear').onclick=()=>{$('search').value='';$('tier').value='';month=0;renderCalendar()};
  $('months').onclick=ev=>{const b=ev.target.closest('[data-month]');if(b){month=Number(b.dataset.month);renderCalendar()}};
  $('weeks').onclick=ev=>{const b=ev.target.closest('[data-event]');if(b){const t=seasonEvents(manifest,season()).find(x=>x.slug===b.dataset.event);if(t)showDetails(t)}};
  $('details').onclick=ev=>{if(ev.target.closest('#back')){$('details').hidden=true;$('calendar').hidden=false;window.scrollTo(0,0)}};
  showSession(sessionStorage.getItem('expansion70-demo')==='1');
}
try{[manifest,snapshot]=await Promise.all(['/candidates_v2.json','/preview-data.json'].map(async url=>{const r=await fetch(url);if(!r.ok)throw Error('Missing local preview data');return r.json()}));start()}catch(err){$('error').textContent=err.message}

'use strict';
// Offline bridge from a recomputed complete Ace tournament to the existing
// ranking defence model. Never publishes to the hosted database.
const {replay}=require('./legacy-tournament-replay-review.cjs'),{reconcile}=require('./ranking-defence-review.cjs'),{digest}=require('./shadow-comparison.cjs'),{mondayAfterPhase,nextMonday}=require('./world-clock.cjs');
const check=(x,m)=>{if(!x)throw Error(m)},copy=x=>JSON.parse(JSON.stringify(x));
const id=x=>typeof x==='string'&&x.length>0&&x.length<=160&&x.trim()===x;
const integer=(x,min=0)=>Number.isSafeInteger(x)&&x>=min;
const world=x=>['ATP','WTA'].includes(x);
const key=(...x)=>JSON.stringify(x);
function prepare(source,config,steps){
 const tournament=replay(source,config,steps);
 check(tournament.status==='completed_review','Completed tournament replay required');
 const publish=mondayAfterPhase(source.edition.season_number,config.policy.last_week);
 const last=Math.max(...tournament.receipts.map(r=>r.end_minute));
 const edition={competition:config.competition_id,series:config.series_id,world:config.world,season:source.edition.season_number,publish_day:publish,status:'completed'};
 const results=tournament.results.map(r=>{
  check(r.competition_id===edition.competition&&r.ranking_publish_absolute_day===publish&&r.ranking_publish_status==='pending'&&integer(r.ranking_points_earned),'Invalid replay ranking reward');
  // Stable synthetic result identity, deliberately not an official UUID.
  return {id:'ace-review:'+digest([r.competition_id,r.player_id]),competition:r.competition_id,player:r.player_id,points:r.ranking_points_earned,publish_day:publish,status:'pending'};
 }).sort((a,b)=>a.player.localeCompare(b.player));
 const body={schema:'ace-legacy-ranking-import-review-v1',review_only:true,production_ready:false,activation_authorized:false,source_authenticated:false,tournament_chain_sha256:tournament.chain_sha256,tournament_sha256:digest(tournament),completion_minute:last,edition,results};
 return {...body,import_sha256:digest(body)};
}
function validateInventory(input,day){
 check(input?.schema==='ace-legacy-weekly-ranking-inventory-v1'&&input.complete_inventory_attested===true&&id(input.inventory_revision)&&input.ranking,'Complete ranking inventory required');
 for(const k of ['players','snapshots','publication_days','imports'])check(Array.isArray(input[k]),'Missing inventory '+k);
 const players=new Map();
 for(const p of input.players){
  check(p&&id(p.player_id)&&world(p.world)&&!players.has(p.player_id)&&integer(p.seed_rating)&&typeof p.moderation_status==='string'&&p.moderation_status.length>0&&typeof p.created_at==='string'&&Number.isFinite(Date.parse(p.created_at)),'Invalid or duplicate ranking player');
  players.set(p.player_id,p);
 }
 const editions=new Map(input.ranking.editions.map(e=>[e.competition,e]));
 for(const r of input.ranking.results)check(players.get(r.player)?.world===editions.get(r.competition)?.world&&players.has(r.player),'Ranking result world/participant mismatch');
 const days=new Set();
 for(const d of input.publication_days){check(integer(d)&&d<=day&&nextMonday(d)===d&&!days.has(d),'Invalid publication history');days.add(d);}
 check(input.ranking.last_day===null?days.size===0:days.has(input.ranking.last_day)&&Math.max(...days)===input.ranking.last_day,'Publication history/clock mismatch');
 const snapKeys=new Set(),positions=new Set();
 for(const r of input.snapshots){
  const k=key(r.player_id,r.game_absolute_day),pos=key(r.world,r.game_absolute_day,r.ranking_position);
  check(players.has(r.player_id)&&players.get(r.player_id).world===r.world&&days.has(r.game_absolute_day)&&integer(r.ranking_position,1)&&integer(r.ranking_points)&&r.season===Math.floor(r.game_absolute_day/366)+1&&!snapKeys.has(k)&&!positions.has(pos),'Invalid or duplicate historical snapshot');
  snapKeys.add(k);positions.add(pos);
 }
 const imports=new Set();
 for(const r of input.imports){check(id(r.competition_id)&&id(r.import_sha256)&&id(r.tournament_chain_sha256)&&!imports.has(r.competition_id),'Invalid or duplicate import receipt');imports.add(r.competition_id);}
 return players;
}
function rank(players,totals,includeRejected){
 const out=[];
 for(const w of ['ATP','WTA']){
  const sorted=players.filter(p=>p.world===w&&(includeRejected||p.moderation_status!=='rejected')).map(p=>({...p,ranking_points:totals[key(w,p.player_id)]??0})).sort((a,b)=>b.ranking_points-a.ranking_points||b.seed_rating-a.seed_rating||Date.parse(a.created_at)-Date.parse(b.created_at)||(a.player_id<b.player_id?-1:a.player_id>b.player_id?1:0));
  sorted.forEach((p,i)=>out.push({player_id:p.player_id,world:w,ranking_position:i+1,ranking_points:p.ranking_points}));
 }
 return out;
}
function apply(source,config,steps,expectedImportSha,input,clock){
 const proposal=prepare(source,config,steps);
 check(proposal.import_sha256===expectedImportSha,'Ranking import evidence changed');
 check(clock&&integer(clock.game_second)&&typeof clock.speed==='number'&&Number.isFinite(clock.speed)&&clock.speed>=0&&clock.speed<=1000&&typeof clock.paused==='boolean','Explicit review clock required');
 const day=Math.floor(clock.game_second/86400);
 check(clock.game_second>=proposal.completion_minute*60,'Tournament completion is not yet due');
 const state=copy(input),players=validateInventory(state,day),e=proposal.edition;
 // Validate the pre-existing normalized ranking inventory without changing it.
 // The reconcile routine is pure; we discard the preliminary projection.
 const priorCheck=reconcile(state.ranking,day);
 check(proposal.results.every(r=>players.get(r.player)?.world===e.world),'Replay entrant missing from world inventory');
 const existing=state.ranking.editions.find(x=>x.competition===e.competition),receipt=state.imports.find(x=>x.competition_id===e.competition);
 check(!state.ranking.editions.some(x=>x.competition!==e.competition&&x.series===e.series&&x.world===e.world&&x.season===e.season),'Conflicting competition edition');
 const rows=state.ranking.results.filter(x=>x.competition===e.competition);
 if(receipt){
  check(receipt.import_sha256===expectedImportSha&&receipt.tournament_chain_sha256===proposal.tournament_chain_sha256&&existing&&digest(existing)===digest(e),'Conflicting ranking import receipt');
  const normalized=rows.map(r=>({...r,status:'pending'})).sort((a,b)=>a.player.localeCompare(b.player));
  check(digest(normalized)===digest(proposal.results),'Conflicting or incomplete imported results');
 }else{
  check(!existing||digest(existing)===digest({...e,status:'unfinished'}),'Existing completed or mismatched edition requires reconciliation');
  check(rows.length===0&&!state.ranking.cycles.some(x=>x.competition===e.competition),'Existing result or cycle requires reconciliation');
  if(existing)Object.assign(existing,e);else state.ranking.editions.push(e);
  state.ranking.results.push(...proposal.results);
  state.imports.push({competition_id:e.competition,import_sha256:expectedImportSha,tournament_chain_sha256:proposal.tournament_chain_sha256});
 }
 let publication=null;
 if(!clock.paused&&clock.speed>0&&nextMonday(day)===day){
  publication=reconcile(state.ranking,day);
  state.ranking=publication.state;
  if(!state.publication_days.includes(day))state.publication_days.push(day);
  state.publication_days.sort((a,b)=>a-b);
  // Snapshot SQL includes all players, unlike the live public ranking query.
  const rows=rank(state.players,publication.totals,true).map(r=>({...r,game_absolute_day:day,season:Math.floor(day/366)+1}));
  state.snapshots=state.snapshots.filter(r=>r.game_absolute_day!==day).concat(rows);
 }
 const totals={};
 for(const c of state.ranking.contributions)if(c.active){const k=key(c.world,c.player);const v=(totals[k]??0)+c.points;check(integer(v)&&v<=2147483647,'Ranking points overflow');totals[k]=v;}
 const previous=state.publication_days.at(-2)??null;
 const history=new Map(state.snapshots.filter(x=>x.game_absolute_day===previous).map(x=>[x.player_id,x]));
 const rankings=rank(state.players,totals,false).map(r=>{const prev=history.get(r.player_id)?.ranking_position??null;return {...r,previous_week_position:prev,rank_change:prev===null?null:prev-r.ranking_position};});
 return {schema:'ace-legacy-weekly-ranking-review-v1',review_only:true,production_ready:false,activation_authorized:false,source_authenticated:false,import_status:receipt?'already_imported':'imported_review',publication_status:clock.paused||clock.speed===0?'paused':publication?'weekly_review':'not_monday',processed:publication?.processed??[],previous_publication_day:previous,rankings,state,state_sha256:digest(state)};
}
module.exports={prepare,apply,rank};

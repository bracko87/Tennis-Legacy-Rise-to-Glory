'use strict';
// Replay-only tournament progression. No public token constructor or accepted
// caller winner. Tokens are process-local references, not security credentials.
const {adapt}=require('./legacy-tournament-adapter-review.cjs'),{digest}=require('./shadow-comparison.cjs');
const {slot,mondayAfterPhase}=require('./world-clock.cjs');
const check=(v,m)=>{if(!v)throw Error(m)},copy=x=>JSON.parse(JSON.stringify(x));
const id=x=>typeof x==='string'&&x.length>0&&x.length<=160&&x.trim()===x;
const money=x=>Number.isSafeInteger(x)&&x>=0;
const tokens=new WeakMap();
function resolved(source,matchId,token){
 const t=tokens.get(token);
 check(t&&t.match.id===matchId&&t.sourceSha===adapt(source).source_sha256,'Verified replay context required');
 return copy({match:t.match,chain:t.chain});
}
function replay(source,config,steps){
 const shared=require('./legacy-shared-schedule-review.cjs'),elig=require('./legacy-eligibility-review.cjs'),effects=require('./legacy-prematch-effects-review.cjs'),{stageFor}=require('./legacy-reward-review.cjs');
 source=copy(source);config=copy(config);steps=copy(steps);
 const a=adapt(source),c=a.frozen,season=c.season_number,sourceSha=a.source_sha256;
 check(config?.schema==='ace-legacy-tournament-replay-config-v1'&&config.competition_id===c.competition_id&&config.edition_id===source.edition.id&&config.world===source.competition.world&&config.currency==='USD'&&id(config.series_id)&&id(config.category_code)&&id(config.evidence_revision),'Explicit tournament replay configuration required');
 const version=Object.hasOwn(config,'review_engine_version')?config.review_engine_version:'ace-tactical-review-0.6';
 check(['ace-tactical-review-0.6','ace-calibrated-review-0.7'].includes(version),'Unsupported tournament review engine');
 const calibrated=version==='ace-calibrated-review-0.7';
 const policy=config.policy;
 check(policy&&id(policy.venue_id)&&Number.isSafeInteger(policy.first_week)&&Number.isSafeInteger(policy.last_week)&&policy.first_week>=1&&policy.last_week>=policy.first_week&&policy.last_week<=52&&Number.isSafeInteger(policy.court_count)&&policy.court_count>=1&&policy.court_count<=100,'Explicit phase policy required');
 check(Array.isArray(config.players)&&config.players.length===c.draw_size,'Full participant classification required');
 const people=new Map();
 for(const p of config.players){check(id(p.player_id)&&!people.has(p.player_id)&&typeof p.human==='boolean'&&(p.human?(Number.isSafeInteger(p.opening_balance)&&id(p.account_revision)):p.opening_balance===null&&p.account_revision===null),'Invalid participant/account classification');people.set(p.player_id,p);}
 check(source.entries.every(x=>people.has(x.player_id)),'Foreign or missing entrant');
 check(Array.isArray(config.rewards),'Explicit reward table required');
 const rewards=new Map();
 for(const r of config.rewards){check(id(r.stage_code)&&!rewards.has(r.stage_code)&&money(r.ranking_points)&&money(r.prize_money_usd)&&r.draw_type==='main_draw'&&r.points_are_bonus===false,'Invalid or duplicate main draw reward');rewards.set(r.stage_code,r);}
 const needed=['winner',...Array.from({length:Math.log2(c.draw_size)},(_,i)=>stageFor(c.draw_size,i+1).stage)];
 check(needed.every(k=>rewards.has(k)),'Missing finishing-stage reward (explicit zero allowed)');
 const originals=new Map(source.matches.map(m=>[m.id,m]));
 const ordered=c.matches.map(m=>({...m,start:slot(season,m.scheduled_season_week,m.scheduled_day,m.scheduled_start_minute)/60})).sort((x,y)=>x.start-y.start||x.round_number-y.round_number||x.match_number-y.match_number);
 for(const m of ordered){check(originals.get(m.match_id).round_label.toLowerCase()===stageFor(c.draw_size,m.round_number).label,'Legacy round label disagrees with topology');}
 check(Array.isArray(steps)&&steps.length<=ordered.length,'Invalid replay step count');
 const completed=new Map(),receipts=[],results=[],transactions=[],balances=new Map(config.players.filter(p=>p.human).map(p=>[p.player_id,p.opening_balance]));
 const publish=mondayAfterPhase(season,policy.last_week);
 let chain=digest({sourceSha,config});
 function participants(m){return m.feeder1===null?[m.player1_id,m.player2_id]:[completed.get(m.feeder1)?.winner_id,completed.get(m.feeder2)?.winner_id];}
 function award(p,m,stage){
  check(!results.some(x=>x.player_id===p),'Duplicate terminal result');
  const reward=rewards.get(stage),person=people.get(p);
  const row={player_id:p,competition_id:c.competition_id,result_code:stage==='winner'?'champion':stage,result_stage_code:stage,ranking_points_earned:reward.ranking_points,qualifying_bonus_points:0,prize_money_earned:reward.prize_money_usd,ranking_publish_status:'pending',ranking_publish_absolute_day:publish};
  results.push(row);
  if(person.human&&reward.prize_money_usd>0){
   const before=balances.get(p),after=before+reward.prize_money_usd;check(Number.isSafeInteger(after),'Balance overflow');
   transactions.push({player_id:p,amount:reward.prize_money_usd,category:'prize_money',subcategory:stage,source_type:'tournament_result',source_id:c.competition_id,idempotency_key:'tournament-prize:'+c.competition_id+':'+p,metadata:{taxable:true,stage_code:stage,ranking_points_earned:reward.ranking_points},game_absolute_day:Math.floor(m.start/1440),balance_before:before,balance_after:after,expected_account_revision:person.account_revision});balances.set(p,after);
  }
 }
 function next(m){
  const pair=participants(m);
  return {match_id:m.match_id,players:pair.map(x=>x??null),start_minute:m.start,round_number:m.round_number,match_revision:originals.get(m.match_id).updated_at};
 }
 for(let i=0;i<steps.length;i++){
  const m=ordered[i],step=steps[i],pair=participants(m),orig=originals.get(m.match_id);
  check(step?.match_id===m.match_id&&step.prior_chain_sha256===chain,'Replay order or prior chain mismatch');
  check(pair.every(id)&&pair[0]!==pair[1]&&!pair.some(p=>results.some(x=>x.player_id===p)),'Preceding winners not available');
  check(step.complete_external_inventory_attested===true&&Array.isArray(step.external_inventory),'Complete external occupancy observation required');
  check(step.external_inventory.every(x=>!originals.has(x.id)),'External inventory may not override tournament receipts');
  const token={};tokens.set(token,{sourceSha,chain,match:{...orig,player1_id:pair[0],player2_id:pair[1]}});
  const inventory=ordered.map(x=>{
   const o=originals.get(x.match_id),r=completed.get(x.match_id),ps=participants(x);
   return {id:x.match_id,competition_id:c.competition_id,venue_id:policy.venue_id,kind:'singles',status:r?(r.completion_reason?'walkover':'completed'):'scheduled',revision:o.updated_at,players:ps.every(id)?ps:[],start_minute:x.start,court:x.court_number,estimated_duration_minutes:o.estimated_duration_minutes,recovery_minutes:60,actual_end_minute:r?.end_minute??null,winner_id:r?.winner_id??null};
  });
  const schedule={schema:'ace-legacy-shared-schedule-observation-v1',complete_inventory_attested:true,consistent_snapshot_attested:true,competition_id:c.competition_id,match_id:m.match_id,inventory_revision:step.inventory_revision,game_second:m.start*60,speed:step.speed,policy,inventory:[...inventory,...step.external_inventory]};
  const gate=shared.prepare(source,schedule,token);
  check(gate.status==='ready_for_review','Replay scheduling blocked: '+gate.status);
  const h=elig.prepare(source,step.health,token);
  check(h.match_id===m.match_id&&h.players.every(p=>p.human===people.get(p.player_id)?.human),'Health classification changed');
  const ctx=step.context;
  check(ctx?.match_id===m.match_id&&ctx.series?.id===config.series_id&&ctx.series?.category_code===config.category_code&&ctx.edition?.id===source.edition.id&&ctx.edition?.tournament_series_id===config.series_id&&ctx.edition?.season_number===season,'Match series evidence mismatch');
  // Require refreshed, distinct evidence revision for every advancing player.
  for(const p of h.players){const prior=receipts.filter(r=>r.players.includes(p.player_id)).at(-1);if(prior)check(prior.evidence_revisions[p.player_id]!==p.evidence_revision,'Fresh advancing player observation required');}
  let effectSha=null;
  if(h.decision==='ready_for_review')effectSha=effects.prepare(source,ctx,step.observations,version,token).review_sha256;
  const out=shared.execute(source,schedule,gate.schedule_sha256,step.health,h.eligibility_sha256,ctx,step.observations,effectSha,token,version);
  check(['simulated_review','walkover_review'].includes(out.status),'Nonterminal replay outcome');
  const medical=out.status==='walkover_review',winner=medical?out.eligibility_result.winner_id:out.eligibility_result.result.winner_id;
  check(pair.includes(winner),'Winner does not belong to replay match');
  if(!medical)check(out.eligibility_result.result.review_engine_version===version,'Executed review engine mismatch');
  const loser=pair.find(p=>p!==winner),end=m.start+(out.played_minutes??0);
  const r={match_id:m.match_id,players:pair,winner_id:winner,loser_id:loser,completion_reason:medical?'health_walkover':null,start_minute:m.start,end_minute:end,played_minutes:out.played_minutes,terminal_sha256:digest(out),evidence_revisions:Object.fromEntries(h.players.map(p=>[p.player_id,p.evidence_revision])),prior_chain_sha256:chain,owner:'ace_review',...(calibrated?{review_engine_version:medical?null:version}:{})};
  // Any actual overrun touching another scheduled resource must be resolved
  // before a tournament can be accepted as a complete review.
  check(out.followup_review_obligations.length===0,'Follow-up rescheduling required; no automatic slot mutation');
  // Earlier simultaneous match simulations are not treated as completed before
  // their modeled end: the shared gate checks the actual resource intervals.
  chain=digest(r);r.receipt_sha256=chain;completed.set(m.match_id,r);receipts.push(r);
  award(loser,m,stageFor(c.draw_size,m.round_number).stage);
  if(m.round_number===Math.log2(c.draw_size))award(winner,m,'winner');
 }
 const done=steps.length===ordered.length;
 if(done)check(results.length===c.draw_size&&new Set(results.map(x=>x.player_id)).size===c.draw_size&&results.filter(x=>x.result_code==='champion').length===1,'Incomplete tournament settlement');
 return {schema:'ace-legacy-tournament-replay-review-v1',review_only:true,production_ready:false,activation_authorized:false,source_authenticated:false,status:done?'completed_review':'partial_review',competition_id:c.competition_id,...(calibrated?{review_engine_version:version}:{}),chain_sha256:chain,receipts,results,transactions,balances:[...balances].map(([player_id,balance])=>({player_id,balance})),champion_id:done?receipts.at(-1).winner_id:null,next:done?null:next(ordered[steps.length])};
}
module.exports={replay,resolved};

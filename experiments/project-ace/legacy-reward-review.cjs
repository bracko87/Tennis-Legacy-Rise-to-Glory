'use strict';
// Offline projection of the Legacy elimination result and gross-prize ledger.
// Re-executes the entire admitted review; never accepts a caller-supplied winner.
const {adapt}=require('./legacy-tournament-adapter-review.cjs'),shared=require('./legacy-shared-schedule-review.cjs');
const {digest}=require('./shadow-comparison.cjs'),{mondayAfterPhase}=require('./world-clock.cjs');
const check=(v,m)=>{if(!v)throw Error(m)};
const natural=x=>Number.isSafeInteger(x)&&x>=0;
const id=x=>typeof x==='string'&&x.trim()===x&&x.length>0&&x.length<=160;
const copy=x=>JSON.parse(JSON.stringify(x));
function stageFor(size,round){
 check([8,16,32,64,128].includes(size)&&Number.isSafeInteger(round)&&round>=1&&round<=Math.log2(size),'Invalid round topology');
 const n=size/2**(round-1);
 return n===2?{stage:'runner_up',label:'final'}:n===4?{stage:'semifinal',label:'semifinal'}:n===8?{stage:'quarterfinal',label:'quarterfinal'}:{stage:'round_'+n,label:'round of '+n};
}
function prepare(source,bundle,rewards){
 const admission=adapt(source),m=source.matches.find(x=>x.id===bundle?.schedule?.match_id);
 check(m&&m.round_number===1,'First-round review only');
 const g=shared.prepare(source,bundle.schedule);
 check(g.schedule_sha256===bundle.schedule_sha&&g.status==='ready_for_review','Schedule is not admitted for settlement review');
 const result=shared.execute(source,bundle.schedule,bundle.schedule_sha,bundle.health,bundle.health_sha,bundle.context,bundle.observations,bundle.effects_sha);
 check(['simulated_review','walkover_review'].includes(result.status),'No terminal review outcome');
 const isMedical=result.status==='walkover_review';
 const outcome=isMedical?result.eligibility_result:result.eligibility_result.result;
 const winner=outcome.winner_id,players=[m.player1_id,m.player2_id];
 check(players.includes(winner),'Invalid review winner');
 const loser=players.find(p=>p!==winner),person=bundle.health.players.find(p=>p.player_id===loser);
 check(person&&typeof person.human==='boolean','Missing participant classification');
 const stage=stageFor(admission.frozen.draw_size,m.round_number);
 check(m.round_label.toLowerCase()===stage.label,'Legacy round label disagrees with bracket topology');
 check(rewards?.schema==='ace-legacy-reward-observation-v1'&&rewards.complete_rewards_attested===true&&rewards.consistent_snapshot_attested===true&&id(rewards.evidence_revision),'Complete reward evidence required');
 check(rewards.competition_id===m.competition_id&&rewards.edition_id===source.edition.id&&rewards.season_number===source.edition.season_number&&rewards.world===source.competition.world&&rewards.currency==='USD','Reward competition identity mismatch');
 check(id(rewards.tournament_series_id)&&id(rewards.category_code)&&rewards.tournament_series_id===bundle.context?.series?.id&&rewards.category_code===bundle.context?.series?.category_code&&bundle.context?.edition?.id===source.edition.id&&bundle.context?.edition?.tournament_series_id===rewards.tournament_series_id,'Reward series linkage mismatch');
 check(rewards.last_schedule_week===g.policy.last_week,'Reward publication phase mismatch');
 check(Array.isArray(rewards.reward_rows),'Missing reward rows');
 const seen=new Set(),rows=rewards.reward_rows.map(r=>{
  check(r&&id(r.stage_code)&&!seen.has(r.stage_code)&&natural(r.ranking_points)&&natural(r.prize_money_usd)&&typeof r.points_are_bonus==='boolean'&&['main_draw','qualification','bonus'].includes(r.draw_type),'Invalid or duplicate reward row');
  seen.add(r.stage_code);return {stage_code:r.stage_code,ranking_points:r.ranking_points,prize_money_usd:r.prize_money_usd,points_are_bonus:r.points_are_bonus,draw_type:r.draw_type};
 }).sort((a,b)=>a.stage_code.localeCompare(b.stage_code));
 const reward=rows.find(x=>x.stage_code===stage.stage);
 check(reward&&reward.draw_type==='main_draw'&&reward.points_are_bonus===false,'Explicit main draw reward required, including zero');
 const publish=mondayAfterPhase(rewards.season_number,rewards.last_schedule_week);
 const matchDay=Math.floor(g.game_second/86400);
 const row={player_id:loser,competition_id:m.competition_id,result_code:stage.stage,result_stage_code:stage.stage,ranking_points_earned:reward.ranking_points,qualifying_bonus_points:0,prize_money_earned:reward.prize_money_usd,ranking_publish_status:'pending',ranking_publish_absolute_day:publish};
 const payment=person.human&&reward.prize_money_usd>0?{player_id:loser,amount:reward.prize_money_usd,category:'prize_money',subcategory:stage.stage,source_type:'tournament_result',source_id:m.competition_id,idempotency_key:'tournament-prize:'+m.competition_id+':'+loser,metadata:{taxable:true,stage_code:stage.stage,ranking_points_earned:reward.ranking_points},game_absolute_day:matchDay}:null;
 const body={schema:'ace-legacy-reward-proposal-v1',review_only:true,production_ready:false,activation_authorized:false,source_authenticated:false,admission_sha256:admission.source_sha256,schedule_sha256:g.schedule_sha256,terminal_sha256:digest(result),reward_sha256:digest({...rewards,reward_rows:rows}),match_id:m.id,match_revision:m.updated_at,winner_id:winner,loser_id:loser,completion_reason:isMedical?'health_walkover':null,result:row,payment,ranking_publication_authorized:false};
 return {...body,proposal_sha256:digest(body)};
}
// Scope is a single competition and supplied account balances, not the global
// finance ledger. Reject pre-existing partial settlement instead of repairing it.
function apply(source,bundle,rewards,expectedSha,state){
 const p=prepare(source,bundle,rewards);
 check(p.proposal_sha256===expectedSha,'Settlement proposal changed');
 check(state?.schema==='ace-legacy-reward-ledger-review-v1'&&state.competition_id===p.result.competition_id&&state.complete_existing_inventory_attested===true&&id(state.inventory_revision),'Complete same-competition ledger required');
 const s=copy(state);
 for(const k of ['results','transactions','receipts','accounts'])check(Array.isArray(s[k]),'Missing ledger '+k);
 const unique=(rows,key)=>{const keys=rows.map(key);check(keys.every(id)&&new Set(keys).size===keys.length,'Duplicate ledger identity');};
 unique(s.results,x=>x.player_id);unique(s.transactions,x=>x.idempotency_key);unique(s.receipts,x=>x.match_id);unique(s.accounts,x=>x.player_id);
 check(s.results.every(x=>x.competition_id===s.competition_id),'Foreign tournament result');
 check(s.transactions.every(x=>x.source_type==='tournament_result'&&x.source_id===s.competition_id&&x.idempotency_key==='tournament-prize:'+s.competition_id+':'+x.player_id&&natural(x.amount)&&x.amount>0&&Number.isSafeInteger(x.balance_before)&&Number.isSafeInteger(x.balance_after)&&x.balance_after-x.balance_before===x.amount),'Invalid tournament payment inventory');
 check(s.accounts.every(x=>x.currency==='USD'&&Number.isSafeInteger(x.balance)&&id(x.revision)),'Invalid supplied account balance or revision');
 const prior=s.receipts.find(x=>x.match_id===p.match_id),existing=s.results.find(x=>x.player_id===p.loser_id),tx=s.transactions.find(x=>x.player_id===p.loser_id);
 if(prior){
  check(prior.proposal_sha256===expectedSha&&existing&&digest(existing)===digest(p.result),'Conflicting or incomplete settlement receipt');
  if(p.payment){check(tx&&Object.entries(p.payment).every(([k,v])=>digest(tx[k])===digest(v))&&digest(tx)===prior.transaction_sha256,'Conflicting existing payment');}
  else check(!tx&&prior.transaction_sha256===null,'Unexpected payment');
  return {status:'already_projected',review_only:true,production_ready:false,proposal:p,state:s,state_sha256:digest(s)};
 }
 check(!existing&&!tx,'Existing result or payment requires authoritative reconciliation');
 check(!s.results.some(x=>x.player_id===p.winner_id),'Winner already has terminal result');
 s.results.push(p.result);
 let transaction=null;
 if(p.payment){
  const a=s.accounts.find(x=>x.player_id===p.loser_id);
  check(a,'Explicit human account required; no default balance');
  const after=a.balance+p.payment.amount;check(Number.isSafeInteger(after),'Balance overflow');
  transaction={...p.payment,balance_before:a.balance,balance_after:after,expected_account_revision:a.revision};
  a.balance=after;s.transactions.push(transaction);
 }
 s.receipts.push({match_id:p.match_id,proposal_sha256:expectedSha,transaction_sha256:transaction?digest(transaction):null});
 return {status:'projected',review_only:true,production_ready:false,proposal:p,state:s,state_sha256:digest(s)};
}
module.exports={stageFor,prepare,apply};

'use strict';
const assert=require('node:assert/strict'),core=require('../worker/worker-core.cjs'),adapter=require('../worker/production-adapter.cjs'),{tick}=require('../worker/live-worker.cjs');
const T={approach:'Balanced',rally:'Balanced rallies',serve:'Balanced',servePlacement:'Automatic',returnGame:'Balanced',returnPosition:'Normal',courtPosition:'Normal baseline',target:'Automatic',risk:'Balanced'};
function profile(i,gear=false){const id=`00000000-0000-4000-8000-00000000000${i}`,rating=i===1?73:65;return {player_id:id,base:{player_id:id,name:`Player ${i}`,playing_style:'All-court',ratings:{serve:rating,return:rating,rally:rating,net:rating},technical:{serve:rating,forehand:rating,backhand:rating},physical:{fitness:72,stamina:70,movement:70},condition:{fatigue:12,sharpness:80,morale:75,confidence:75,focus:70},surface_multiplier:1.015},support:{player_id:id,ratings:{serve:1,return:1,rally:1},equipment_support:{effective_serve_pct:gear?2:0,effective_return_pct:0,effective_rally_pct:0,effective_net_pct:0},equipment_missing:{racket:false,shoes:false,apparel:false},staff_support:{match_multiplier:gear?1.0044:1}},injury:{can_compete:true,skill_modifiers:{}},hand:i===1?'left':'right',tactics:{...T}};}
function snapshot(seed=1,world='ATP',category='tour_250',gear=false){return {schema:'ace-production-input-v1',match_id:'00000000-0000-4000-8000-000000000009',world,category,seed,surface:'hard',weather:{environment:'outdoor',temperature_c:34,wind_kmh:12,precipitation:'none',heat_index:.3,wind_index:.12},players:[profile(1,gear),profile(2)]};}

// Paired counterfactuals: same snapshot, seed, score, RNG and checkpoint.
// Only the owner's coaching command differs. Never inspect a live match.
const cases=[
 ['approach',{approach:'Aggressive'}],['rally',{rally:'Extend rallies'}],
 ['serve',{serve:'Power serving'}],['servePlacement',{servePlacement:'Wide'}],
 ['returnGame',{returnGame:'Attack second serve'}],['returnPosition',{returnPosition:'Deeper'}],
 ['courtPosition',{courtPosition:'Net attack'}],['target',{target:'Backhand'}],
 ['risk',{risk:'Aggressive'}]
];
const bundle={approach:'Aggressive',serve:'Power serving',risk:'Aggressive',rally:'Extend rallies',returnGame:'Attack second serve',target:'Backhand'};
const pointSignature=points=>points.map(({winner,server,first,ace,df,ue,long})=>[winner,server,first,ace,df,ue,long]);
const newPoints=(before,after)=>after.state.events.slice(before.state.events.length).filter(e=>e.kind==='point');
const same=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
function initial(i){
 const s=snapshot(Math.imul(i+1,2654435761)>>>0,i%2?'ATP':'WTA','tour_250');
 s.surface=['hard','clay','grass'][i%3];
 // A deliberate asymmetry makes targeting and positional effects observable.
 s.players[0].base.technical.backhand=49;s.players[1].base.technical.backhand=45;
 s.players[0].base.technical.forehand=80;s.players[1].base.technical.forehand=76;
 const cp=adapter.start(s);
 return core.advance(cp,cp);
}
async function liveAdvance(cp,coaching){
 let committed=null;
 const rpc=async(name,args)=>{
  if(name==='ace_live_claim_v1')return {match_id:cp.matchId,revision:cp.revision,checkpoint:structuredClone(cp),lease_token:'synthetic',coaching,ready_to_settle:false};
  assert.equal(name,'ace_live_commit_v1');assert.equal(args.p_expected_revision,cp.revision);assert.equal(args.p_expected_digest,cp.sha256);assert.equal(args.p_token,'synthetic');
  committed=args.p_checkpoint;return {status:'active',revision:committed.revision};
 };
 await tick(rpc);assert(committed);return committed;
}
async function main(){
 const sample=Array.from({length:24},(_,i)=>initial(i));
 const results=[];
 for(const [control,patch] of cases){
  let probabilityChanged=0,pointEventsChanged=0,gameWinnerChanged=0,conditionChanged=0;
  let firstEventForOwner=[0,0],bySide=[0,0];
  for(const cp of sample)for(const side of [0,1]){
   const baseline=core.advance(cp,cp),coached=await liveAdvance(cp,[{side,patch}]);
   assert.deepEqual(coached,core.advance(cp,cp,[{side,patch}]));
   assert.deepEqual(coached.state.events.slice(0,cp.state.events.length),cp.state.events,'Already-played points must not change');
   assert.deepEqual(coached.state.tactics[1-side],baseline.state.tactics[1-side],'Opponent tactics must remain unchanged');
   assert.equal(coached.state.tactics[side][control],patch[control]);
   assert.equal(coached.state.events.slice(cp.state.events.length).filter(e=>e.kind==='tactics'&&e.side===side).length,1);
   const a=newPoints(cp,baseline),b=newPoints(cp,coached);
   if(a[0].probability!==b[0].probability){probabilityChanged++;bySide[side]++;}
   if(!same(pointSignature(a),pointSignature(b)))pointEventsChanged++;
   if(a[0].server===side)firstEventForOwner[side]++;
   if(!same(a.at(-1).conditions,b.at(-1).conditions))conditionChanged++;
   if(baseline.state.events.findLast(e=>e.kind==='game_end').winner!==coached.state.events.findLast(e=>e.kind==='game_end').winner)gameWinnerChanged++;
  }
  assert(probabilityChanged+pointEventsChanged+conditionChanged>0,control+' must produce a measurable engine effect');
  assert(firstEventForOwner.every(x=>x>0&&x<sample.length),'Both service and return contexts must be exercised');
  results.push({control,paired_games:sample.length*2,probability_changed:probabilityChanged,point_events_changed:pointEventsChanged,game_winner_changed:gameWinnerChanged,conditions_changed:conditionChanged,probability_changes_by_side:bySide});
 }
 function finish(cp){let n=0;while(cp.state.status!=='completed'&&n++<100)cp=core.advance(cp,cp);assert.equal(cp.state.status,'completed');return adapter.replay(cp,cp);}
 let winners=0,scores=0,stats=0,improved=0,worsened=0,unchanged=0;
 for(const cp of sample){
  const before=finish(core.advance(cp,cp)),after=finish(await liveAdvance(cp,[{side:0,patch:bundle}]));
  if(before.winner_side!==after.winner_side)winners++;
  if(!same(before.final_score,after.final_score))scores++;
  if(!same(before.player1_stats,after.player1_stats)||!same(before.player2_stats,after.player2_stats))stats++;
  const delta=after.player1_stats.total_points_won/after.total_points-before.player1_stats.total_points_won/before.total_points;
  if(delta>0)improved++;else if(delta<0)worsened++;else unchanged++;
 }
 assert(scores>0&&stats>0,'Coaching must change actual completed-match outputs for some paired seeds');
 console.log(JSON.stringify({status:'PASS',controls:results,paired_completed_matches:sample.length,match_winner_changed:winners,final_score_changed:scores,official_stats_changed:stats,coached_point_share_improved:improved,coached_point_share_worsened:worsened,coached_point_share_unchanged:unchanged,prior_events_preserved:true,opponent_tactics_unchanged:true,scope:'actual engine and live worker, mock RPC, synthetic same-seed counterfactuals; not production and no guaranteed advantage'}));
}
main().catch(e=>{console.error(e.stack);process.exitCode=1;});

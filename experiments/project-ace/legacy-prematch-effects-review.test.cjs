'use strict';
const assert=require('node:assert/strict'),{fixture,id}=require('./legacy-tournament-fixture.cjs'),{equipmentProjection,tacticProjection,prepare,simulate}=require('./legacy-prematch-effects-review.cjs'),sample=require('./sample-legacy-snapshot.json');
const source=fixture(),m=source.matches[0];
const support={serve_pct:0,return_pct:0,rally_pct:0,net_pct:0,focus_pct:0,stamina_pct:0,heat_resistance_pct:0,cold_resistance_pct:0};
const equipment={human:true,support,missing:{racket:false,shoes:false,apparel:false}};
const tactic={source:'match_override',preset:'Balanced',approach:'Balanced',rally:'Balanced rallies',serve:'Balanced',servePlacement:'Automatic',returnGame:'Balanced',returnPosition:'Normal',courtPosition:'Normal baseline',target:'Automatic',risk:'Balanced'};
const context={schema:'ace-legacy-prematch-observation-v1',consistent_pre_match_attested:true,match_id:m.id,match_updated_at:m.updated_at,competition_id:m.competition_id,review_revision:0,ace_seed:127,edition:{id:source.edition.id,season_number:2,tournament_series_id:id(900)},series:{id:id(900),surface:'Hard',environment:'outdoor',category_code:'grand_slam_2000',name:'Synthetic tournament',city:'Test City',country_code:'XX'},weather:{status:'ready',environment:'outdoor',temperature_c:21,wind_kmh:5,precipitation:'none',can_delay_match:false,seed:'synthetic-weather'},players:[m.player1_id,m.player2_id].map((player_id,i)=>{const s=sample.players[i].skills;const fields=ks=>Object.fromEntries(ks.split(' ').map(k=>[k,s[k]]));return {playing_hand:i?'left':'right',equipment_class:'performance',equipment_evidence:'synthetic-gear-'+i,profile:{player_id,surface:'hard',preferred_surface:s.preferred_surface,playing_style:s.playing_style,technical:fields('serve forehand backhand return_skill volley slice drop_shot lob smash'),physical:fields('fitness stamina recovery movement'),condition:fields('fatigue sharpness morale confidence focus')}};})};
const obs=[m.player1_id,m.player2_id].map(player_id=>({player_id,match_id:m.id,match_updated_at:m.updated_at,evidence_revision:'synthetic-v1',equipment:structuredClone(equipment),tactic:{...tactic}}));
const p=equipmentProjection({...equipment,support:{...support,serve_pct:10,return_pct:1,focus_pct:5,stamina_pct:5,heat_resistance_pct:4},missing:{racket:true,shoes:true,apparel:true}},28);
const near=(a,b)=>assert.ok(Math.abs(a-b)<1e-12,String(a)+' != '+b);
near(p.climate,1.4);near(p.pct.serve,4);near(p.pct.return,3);near(p.pct.rally,2.5);
near(p.multipliers.serve,1.04*.65*.97);near(p.multipliers.return,1.03*.65*.93*.97);
near(equipmentProjection({...equipment,support:{...support,cold_resistance_pct:4}},12).climate,1.4);
near(equipmentProjection(equipment,21).multipliers.rally,1);
assert.throws(()=>equipmentProjection({...equipment,human:false,missing:{...equipment.missing,racket:true}},21));
assert.throws(()=>equipmentProjection({...equipment,support:{...support,focus_pct:null}},21));
assert.throws(()=>tacticProjection({...tactic,serve:'invalid'}));
const a=prepare(source,context,obs);assert.equal(a.blockers.length,0);assert.equal(a.base.frozen.snapshot.players[0].equipment,'standard');
const r=simulate(source,context,obs,a.review_sha256);assert.equal(r.production_ready,false);assert.ok(r.total_points>0);assert.deepEqual(simulate(source,context,obs,a.review_sha256),r);
const changed=structuredClone(obs);changed[0].equipment.missing.racket=true;changed[0].equipment.missing.shoes=true;changed[0].tactic.approach='Aggressive';
const b=prepare(source,context,changed);assert.notEqual(a.review_sha256,b.review_sha256);assert.throws(()=>simulate(source,context,changed,a.review_sha256));
const rb=simulate(source,context,changed,b.review_sha256);assert.equal(rb.tactics[0].approach,'Aggressive');assert.notEqual(rb.point_trace_sha256,r.point_trace_sha256);
for(const [k,v] of Object.entries({serve:'Serve + 1',servePlacement:'Wide',returnGame:'Aggressive return',returnPosition:'Closer',courtPosition:'Net attack',target:'Second serve',risk:'Aggressive'})){
 const x=structuredClone(obs);x[0].tactic[k]=v;const t=prepare(source,context,x);assert.equal(t.blockers.length,1);assert.throws(()=>simulate(source,context,x,t.review_sha256),/Unsupported tactical/);
}
assert.throws(()=>prepare(source,context,[...obs].reverse()));
const stale=structuredClone(obs);stale[0].match_updated_at='stale';assert.throws(()=>prepare(source,context,stale));
console.log('PASS source-shaped equipment modifiers, stacked penalties, identity and deterministic tactical simulation; seven unsupported tactic fields fail closed');

const v3='ace-tactical-review-0.6';
const neutralV3=prepare(source,context,obs,v3);
assert.notEqual(neutralV3.review_sha256,a.review_sha256);
assert.equal(simulate(source,context,obs,neutralV3.review_sha256,v3).point_trace_sha256,r.point_trace_sha256);
assert.throws(()=>simulate(source,context,obs,neutralV3.review_sha256));
const full=structuredClone(obs);
Object.assign(full[0].tactic,{preset:'Attack',serve:'Serve + 1',servePlacement:'Wide',returnGame:'Aggressive return',returnPosition:'Closer',courtPosition:'Net attack',target:'Second serve',risk:'Aggressive'});
full[0].equipment.missing.shoes=true;
const c=prepare(source,context,full,v3);assert.equal(c.blockers.length,0);
const rc=simulate(source,context,full,c.review_sha256,v3);assert.equal(rc.tactics[0].servePlacement,'Wide');assert.equal(rc.tactics[0].risk,'Aggressive');assert.notEqual(rc.point_trace_sha256,r.point_trace_sha256);assert.deepEqual(simulate(source,context,full,c.review_sha256,v3),rc);
console.log('PASS opt-in review v0.6: neutral trace parity, full tactical observation, digest version binding and deterministic execution');

const eligibility=require('./legacy-eligibility-review.cjs');
const day=368,minute=day*1440+m.scheduled_start_minute;
const eligibilityEvidence={schema:'ace-legacy-match-eligibility-observation-v1',complete_health_attested:true,consistent_snapshot_attested:true,match_id:m.id,competition_id:m.competition_id,match_updated_at:m.updated_at,match_absolute_day:day,target_absolute_minute:minute,observed_absolute_minute:minute,players:obs.map(o=>({player_id:o.player_id,human:true,evidence_revision:o.evidence_revision,career_status:'active',health_records:[],travel:{status:'normal',basis:'planned_travel_leg',departure_absolute_minute:(day-1)*1440+540,arrival_absolute_minute:(day-1)*1440+840,ready_absolute_minute:(day-1)*1440+930,pre_match_arrival_buffer_minutes:90,target_absolute_minute:minute,actual_presence_confirmed:true}}))};
const g=eligibility.prepare(source,eligibilityEvidence);
assert.deepEqual(eligibility.execute(source,eligibilityEvidence,g.eligibility_sha256,context,obs,neutralV3.review_sha256).result,simulate(source,context,obs,neutralV3.review_sha256,v3));
const rev=structuredClone(obs);rev[0].evidence_revision='other';assert.throws(()=>eligibility.execute(source,eligibilityEvidence,g.eligibility_sha256,context,rev,neutralV3.review_sha256),/revision/);
const unavailable=structuredClone(eligibilityEvidence);unavailable.players[0].travel.actual_presence_confirmed=false;const held=eligibility.prepare(source,unavailable);assert.equal(eligibility.execute(source,unavailable,held.eligibility_sha256,context,obs,neutralV3.review_sha256).status,'held');
console.log('PASS eligibility-gated v0.6 simulation, same evidence revision and travel hold');

const shared=require('./legacy-shared-schedule-review.cjs'),{slot}=require('./world-clock.cjs');
const scheduleEvidence={schema:'ace-legacy-shared-schedule-observation-v1',complete_inventory_attested:true,consistent_snapshot_attested:true,competition_id:m.competition_id,match_id:m.id,inventory_revision:'synthetic-v1',game_second:minute*60,speed:6,policy:{venue_id:id(800),first_week:1,last_week:1,court_count:4},inventory:source.matches.map(x=>({id:x.id,competition_id:x.competition_id,venue_id:id(800),kind:'singles',status:'scheduled',revision:x.updated_at,players:x.player1_id?[x.player1_id,x.player2_id]:[],start_minute:slot(2,x.scheduled_season_week,x.scheduled_day,x.scheduled_start_minute)/60,court:x.court_number,estimated_duration_minutes:x.estimated_duration_minutes,recovery_minutes:60,actual_end_minute:null,winner_id:null}))};
const sched=shared.prepare(source,scheduleEvidence);
const combined=shared.execute(source,scheduleEvidence,sched.schedule_sha256,eligibilityEvidence,g.eligibility_sha256,context,obs,neutralV3.review_sha256);
assert.equal(combined.status,'simulated_review');assert.ok(combined.played_minutes>=60);assert.equal(combined.activation_authorized,false);
assert.deepEqual(combined.eligibility_result.result,simulate(source,context,obs,neutralV3.review_sha256,v3));
assert.throws(()=>shared.execute(source,scheduleEvidence,sched.schedule_sha256,{...eligibilityEvidence,observed_absolute_minute:minute+1},g.eligibility_sha256),/mismatch/);
console.log('PASS shared scheduling and eligibility composed with deterministic match engine');

const rewardReview=require('./legacy-reward-review.cjs');
const officialShape=structuredClone(source);
for(const row of officialShape.matches)row.round_label=rewardReview.stageFor(8,row.round_number).label;
const officialSchedule=shared.prepare(officialShape,scheduleEvidence);
const officialHealth=eligibility.prepare(officialShape,eligibilityEvidence);
const officialEffects=prepare(officialShape,context,obs,v3);
const bundle={schedule:scheduleEvidence,schedule_sha:officialSchedule.schedule_sha256,health:eligibilityEvidence,health_sha:officialHealth.eligibility_sha256,context,observations:obs,effects_sha:officialEffects.review_sha256};
const rewards={schema:'ace-legacy-reward-observation-v1',complete_rewards_attested:true,consistent_snapshot_attested:true,evidence_revision:'synthetic-v1',competition_id:m.competition_id,edition_id:source.edition.id,season_number:2,world:'ATP',currency:'USD',tournament_series_id:context.series.id,category_code:context.series.category_code,last_schedule_week:1,reward_rows:[{stage_code:'quarterfinal',ranking_points:45,prize_money_usd:1000,draw_type:'main_draw',points_are_bonus:false}]};
const proposal=rewardReview.prepare(officialShape,bundle,rewards);
assert.equal(proposal.result.ranking_points_earned,45);assert.equal(proposal.result.ranking_publish_status,'pending');assert.equal(proposal.result.ranking_publish_absolute_day,375);assert.equal(proposal.payment.metadata.taxable,true);
const opening={schema:'ace-legacy-reward-ledger-review-v1',competition_id:m.competition_id,complete_existing_inventory_attested:true,inventory_revision:'synthetic-ledger',results:[],transactions:[],receipts:[],accounts:obs.map(o=>({player_id:o.player_id,currency:'USD',balance:-500,revision:'1'}))};
const posted=rewardReview.apply(officialShape,bundle,rewards,proposal.proposal_sha256,opening);
assert.equal(posted.state.results.length,1);assert.equal(posted.state.transactions.length,1);assert.equal(posted.state.transactions[0].balance_after,500);assert.equal(opening.transactions.length,0);
assert.equal(rewardReview.apply(officialShape,bundle,rewards,proposal.proposal_sha256,posted.state).status,'already_projected');
assert.deepEqual(rewardReview.apply(officialShape,bundle,rewards,proposal.proposal_sha256,posted.state).state,posted.state);
const tampered=structuredClone(posted.state);tampered.transactions[0].amount++;assert.throws(()=>rewardReview.apply(officialShape,bundle,rewards,proposal.proposal_sha256,tampered));
const partial=structuredClone(posted.state);partial.receipts=[];assert.throws(()=>rewardReview.apply(officialShape,bundle,rewards,proposal.proposal_sha256,partial),/Existing result/);
const absentAccount=structuredClone(opening);absentAccount.accounts=[];assert.throws(()=>rewardReview.apply(officialShape,bundle,rewards,proposal.proposal_sha256,absentAccount),/Explicit human/);
const changedReward=structuredClone(rewards);changedReward.reward_rows[0].prize_money_usd=2000;assert.throws(()=>rewardReview.apply(officialShape,bundle,changedReward,proposal.proposal_sha256,opening),/changed/);
const noPrize=structuredClone(rewards);noPrize.reward_rows[0].prize_money_usd=0;const zero=rewardReview.prepare(officialShape,bundle,noPrize);assert.equal(zero.payment,null);assert.equal(rewardReview.apply(officialShape,bundle,noPrize,zero.proposal_sha256,opening).state.transactions.length,0);
const med=structuredClone(eligibilityEvidence);med.players[0].health_records=[{id:'synthetic-injury',kind:'injury',status:'active',onset_absolute_day:day-1,tournament_return_absolute_day:day+1,expected_full_recovery_absolute_day:day+2,performance_penalty:.1}];const medicalBundle={...bundle,health:med,health_sha:eligibility.prepare(officialShape,med).eligibility_sha256};
const medicalProposal=rewardReview.prepare(officialShape,medicalBundle,rewards);assert.equal(medicalProposal.completion_reason,'health_walkover');assert.equal(medicalProposal.loser_id,m.player1_id);assert.equal(medicalProposal.result.prize_money_earned,1000);
const aiMed=structuredClone(med);aiMed.players[0].human=false;aiMed.players[0].travel=null;const aiBundle={...bundle,health:aiMed,health_sha:eligibility.prepare(officialShape,aiMed).eligibility_sha256};
const aiProposal=rewardReview.prepare(officialShape,aiBundle,rewards);assert.equal(aiProposal.payment,null);assert.equal(aiProposal.result.ranking_points_earned,45);
assert.equal(rewardReview.apply(officialShape,aiBundle,rewards,aiProposal.proposal_sha256,opening).state.transactions.length,0);
for(const change of [x=>x.reward_rows=[],x=>x.reward_rows.push(x.reward_rows[0]),x=>x.currency='EUR',x=>x.last_schedule_week=2,x=>x.tournament_series_id=id(999),x=>x.reward_rows[0].ranking_points=-1]){
 const x=structuredClone(rewards);change(x);assert.throws(()=>rewardReview.prepare(officialShape,bundle,x));
}
console.log('PASS integrated gross prize and pending ranking projection, medical/AI and zero reward, replay, conflict rejection and explicit balances');

const tournamentReplay=require('./legacy-tournament-replay-review.cjs');
const tc={schema:'ace-legacy-tournament-replay-config-v1',competition_id:m.competition_id,edition_id:source.edition.id,world:'ATP',currency:'USD',series_id:context.series.id,category_code:context.series.category_code,evidence_revision:'synthetic-full',policy:scheduleEvidence.policy,players:source.entries.map((x,i)=>({player_id:x.player_id,human:i%2===0,opening_balance:i%2===0?-500:null,account_revision:i%2===0?'1':null})),rewards:[['quarterfinal',45,1000],['semifinal',90,2000],['runner_up',150,3000],['winner',250,5000]].map(([stage_code,ranking_points,prize_money_usd])=>({stage_code,ranking_points,prize_money_usd,draw_type:'main_draw',points_are_bonus:false}))};
function buildTournament(config){
const steps=[];let state=tournamentReplay.replay(officialShape,config,steps);
for(let i=0;i<7;i++){
 const n=state.next,match=officialShape.matches.find(x=>x.id===n.match_id),d=Math.floor(n.start_minute/1440),rev='match-observation-'+i;
 const localContext={...structuredClone(context),match_id:n.match_id,match_updated_at:n.match_revision,review_revision:i,ace_seed:127+i,players:n.players.map((p,k)=>{const x=structuredClone(context.players[k]);x.profile.player_id=p;return x;})};
 const health={...structuredClone(eligibilityEvidence),match_id:n.match_id,match_updated_at:n.match_revision,match_absolute_day:d,target_absolute_minute:n.start_minute,observed_absolute_minute:n.start_minute,players:n.players.map(p=>{const human=config.players.find(x=>x.player_id===p).human;return {player_id:p,human,evidence_revision:rev,career_status:'active',health_records:[],travel:human?{status:'normal',basis:'planned_travel_leg',departure_absolute_minute:(d-1)*1440+540,arrival_absolute_minute:(d-1)*1440+840,ready_absolute_minute:(d-1)*1440+930,pre_match_arrival_buffer_minutes:90,target_absolute_minute:n.start_minute,actual_presence_confirmed:true}:null};})};
 // First match is an unplayed medical walkover; all remaining matches use engine.
 if(i===0)health.players[0].health_records=[{id:'injury',kind:'injury',status:'active',onset_absolute_day:d-1,tournament_return_absolute_day:d+1,expected_full_recovery_absolute_day:d+2,performance_penalty:.1}];
 const observations=n.players.map(p=>({player_id:p,match_id:n.match_id,match_updated_at:n.match_revision,evidence_revision:rev,equipment:{...structuredClone(equipment),human:config.players.find(x=>x.player_id===p).human},tactic:{...tactic}}));
 if(config.review_engine_version==='ace-calibrated-review-0.7'&&i>0){
  localContext.players[0].profile.condition.fatigue=[0,25,55,75,38,10,60][i];
  Object.assign(observations[0].tactic,{risk:'Aggressive',servePlacement:'Wide',returnPosition:'Deeper'});
  if(observations[0].equipment.human)observations[0].equipment.missing.shoes=true;
 }
 steps.push({match_id:n.match_id,prior_chain_sha256:state.chain_sha256,inventory_revision:rev,speed:6,complete_external_inventory_attested:true,external_inventory:[],health,context:localContext,observations});
 state=tournamentReplay.replay(officialShape,config,steps);
}
return {steps,state};
}
const {steps,state}=buildTournament(tc);
assert.equal(state.status,'completed_review');assert.equal(state.receipts.length,7);assert.equal(state.results.length,8);assert.equal(state.transactions.length,4);assert.equal(state.receipts[0].completion_reason,'health_walkover');assert.equal(state.results.find(x=>x.player_id===state.champion_id).result_stage_code,'winner');assert.equal(state.results.find(x=>x.player_id===state.champion_id).ranking_points_earned,250);
assert.deepEqual(tournamentReplay.replay(officialShape,tc,steps),state);
assert.equal(state.receipts[4].players[0],state.receipts[0].winner_id);assert.equal(state.receipts[4].players[1],state.receipts[1].winner_id);
const bad=structuredClone(steps);bad[4].health.players.reverse();assert.throws(()=>tournamentReplay.replay(officialShape,tc,bad));
const forged=structuredClone(steps);forged[4].prior_chain_sha256='forged';assert.throws(()=>tournamentReplay.replay(officialShape,tc,forged),/chain/);
const reused=structuredClone(steps);reused[4].health.players[0].evidence_revision=steps[0].health.players[0].evidence_revision;assert.throws(()=>tournamentReplay.replay(officialShape,tc,reused),/Fresh/);
assert.throws(()=>tournamentReplay.resolved(officialShape,steps[4].match_id,{}),/Verified replay/);
assert.throws(()=>prepare(officialShape,steps[4].context,steps[4].observations,v3),/first-round/);
const unsafe=structuredClone(steps);unsafe[0].speed=0;assert.throws(()=>tournamentReplay.replay(officialShape,tc,unsafe),/paused/);
console.log('PASS complete eight-player tournament review: 7 receipts, 8 terminal results, 4 human prizes, medical advancement, champion and replay chain');

const weekly=require('./legacy-weekly-ranking-review.cjs');
const ri=weekly.prepare(officialShape,tc,steps);
assert.equal(ri.results.length,8);assert.throws(()=>weekly.prepare(officialShape,tc,steps.slice(0,6)),/Completed/);
const oldComp=id(991),otherComp=id(992),orphanComp=id(993),absentId=id(994),wtaId=id(995),rejectedId=id(996);
const pOld=state.champion_id;
const oldEdition={competition:oldComp,series:tc.series_id,world:'ATP',season:1,publish_day:30,status:'completed'};
const wtaEdition={competition:otherComp,series:tc.series_id,world:'WTA',season:1,publish_day:58,status:'completed'};
const orphanEdition={competition:orphanComp,series:id(990),world:'ATP',season:1,publish_day:2,status:'completed'};
const oldResults=[{id:'old-champion',competition:oldComp,player:pOld,points:500,publish_day:30,status:'published'},{id:'old-absent',competition:oldComp,player:absentId,points:100,publish_day:30,status:'published'},{id:'old-wta',competition:otherComp,player:wtaId,points:300,publish_day:58,status:'published'},{id:'old-orphan',competition:orphanComp,player:pOld,points:50,publish_day:2,status:'published'}];
const editions=[oldEdition,wtaEdition,orphanEdition];
const rankingInventory={schema:'ace-legacy-weekly-ranking-inventory-v1',complete_inventory_attested:true,inventory_revision:'synthetic-ranking',players:[...tc.players.map(p=>({player_id:p.player_id,world:'ATP',seed_rating:0,created_at:'2026-01-01T00:00:00Z',moderation_status:'approved'})),{player_id:absentId,world:'ATP',seed_rating:0,created_at:'2026-01-01T00:00:00Z',moderation_status:'approved'},{player_id:wtaId,world:'WTA',seed_rating:0,created_at:'2026-01-01T00:00:00Z',moderation_status:'approved'},{player_id:rejectedId,world:'ATP',seed_rating:100,created_at:'2026-01-01T00:00:00Z',moderation_status:'rejected'}],ranking:{editions:[...editions,{...ri.edition,status:'unfinished'}],results:oldResults,contributions:oldResults.map(r=>{const e=editions.find(x=>x.competition===r.competition);return {result_id:r.id,competition:e.competition,series:e.series,world:e.world,season:e.season,player:r.player,points:r.points,awarded_day:r.publish_day,expires_day:r.publish_day+366,active:true};}),cycles:editions.map(e=>({competition:e.competition,processed_day:e.publish_day})),last_day:58},publication_days:[2,30,58],snapshots:[{player_id:pOld,world:'ATP',season:1,game_absolute_day:58,ranking_position:1,ranking_points:550},{player_id:absentId,world:'ATP',season:1,game_absolute_day:58,ranking_position:2,ranking_points:100},{player_id:wtaId,world:'WTA',season:1,game_absolute_day:58,ranking_position:1,ranking_points:300}],imports:[]};
const rankingBefore=JSON.stringify(rankingInventory);
const clk=(d,paused=false)=>({game_second:d*86400,speed:paused?0:6,paused});
const staged=weekly.apply(officialShape,tc,steps,ri.import_sha256,rankingInventory,clk(374));
assert.equal(staged.publication_status,'not_monday');assert.equal(staged.state.ranking.results.filter(r=>r.competition===tc.competition_id&&r.status==='pending').length,8);assert.equal(staged.rankings.find(r=>r.player_id===pOld).ranking_points,550);
const halted=weekly.apply(officialShape,tc,steps,ri.import_sha256,staged.state,clk(375,true));assert.equal(halted.publication_status,'paused');assert.deepEqual(halted.state,staged.state);
const published=weekly.apply(officialShape,tc,steps,ri.import_sha256,staged.state,clk(375));
assert.equal(published.processed.length,1);assert.equal(published.processed[0].activated,8);assert.equal(published.state.ranking.contributions.filter(r=>r.competition===tc.competition_id&&r.active).length,8);
assert.equal(published.rankings.find(r=>r.player_id===pOld).ranking_points,250);assert.equal(published.rankings.find(r=>r.player_id===absentId).ranking_points,0);assert.equal(published.rankings.find(r=>r.player_id===wtaId).ranking_points,300);
const why=x=>published.state.ranking.contributions.find(r=>r.result_id===x).reason;
assert.equal(why('old-champion'),'next_edition_result');assert.equal(why('old-absent'),'next_edition_no_result');assert.equal(why('old-orphan'),'scheduled_expiration');
assert.equal(published.previous_publication_day,58);assert.equal(published.rankings.find(r=>r.player_id===pOld).rank_change,0);assert.equal(published.rankings.some(r=>r.player_id===rejectedId),false);assert.ok(published.state.snapshots.some(r=>r.player_id===rejectedId&&r.game_absolute_day===375));
const twice=weekly.apply(officialShape,tc,steps,ri.import_sha256,published.state,clk(375));assert.deepEqual(twice.state,published.state);assert.equal(twice.processed.length,0);assert.equal(twice.import_status,'already_imported');
assert.equal(JSON.stringify(rankingInventory),rankingBefore);
assert.throws(()=>weekly.apply(officialShape,tc,steps,ri.import_sha256,published.state,clk(374)));
assert.throws(()=>weekly.apply(officialShape,tc,steps,ri.import_sha256,rankingInventory,clk(369)),/not yet due/);
const corrupt=structuredClone(published.state);corrupt.ranking.results.find(r=>r.competition===tc.competition_id).points++;assert.throws(()=>weekly.apply(officialShape,tc,steps,ri.import_sha256,corrupt,clk(375)));
console.log('PASS complete tournament ranking import, Monday publication, points defence/expiry, ATP/WTA isolation, history, paused clock and idempotent replay');

function calibratedFixture(){
 const config={...structuredClone(tc),review_engine_version:'ace-calibrated-review-0.7'};
 const {steps,state}=buildTournament(config);
 assert.equal(state.review_engine_version,config.review_engine_version);
 assert.equal(state.status,'completed_review');assert.equal(state.receipts.length,7);assert.equal(state.results.length,8);assert.equal(state.transactions.length,4);
 assert.equal(state.receipts[0].completion_reason,'health_walkover');assert.equal(state.receipts[0].review_engine_version,null);
 assert.ok(state.receipts.slice(1).every(r=>r.review_engine_version===config.review_engine_version&&r.completion_reason===null));
 assert.deepEqual(tournamentReplay.replay(officialShape,config,steps),state);
 assert.throws(()=>tournamentReplay.replay(officialShape,tc,steps),/chain/);
 assert.throws(()=>tournamentReplay.replay(officialShape,{...config,review_engine_version:'unknown'},[]),/Unsupported/);
 const proposal=weekly.prepare(officialShape,config,steps);
 const staged=weekly.apply(officialShape,config,steps,proposal.import_sha256,rankingInventory,clk(374));
 const published=weekly.apply(officialShape,config,steps,proposal.import_sha256,staged.state,clk(375));
 assert.equal(published.state.ranking.contributions.filter(r=>r.competition===config.competition_id&&r.active).length,8);
 assert.equal(published.rankings.find(r=>r.player_id===state.champion_id).ranking_points,250);
 assert.equal(published.rankings.find(r=>r.player_id===wtaId).ranking_points,300);
 assert.equal(JSON.stringify(rankingInventory),rankingBefore);
 assert.deepEqual(weekly.apply(officialShape,config,steps,proposal.import_sha256,published.state,clk(375)).state,published.state);
 return {officialShape,tc:config,steps,state,rankingInventory,published};
}
const candidate=calibratedFixture();
const c7=prepare(source,context,full,'ace-calibrated-review-0.7');
assert.equal(c7.blockers.length,0);
assert.throws(()=>simulate(source,context,full,c7.review_sha256,v3),/changed/);
assert.equal(simulate(source,context,full,c7.review_sha256,'ace-calibrated-review-0.7').review_engine_version,'ace-calibrated-review-0.7');
console.log('PASS calibrated 0.7 opt-in complete draw, 6 version-bound played matches, 1 unplayed walkover, 8 results, 4 prizes, weekly ranking, digest rejection');
module.exports={officialShape,tc,steps,state,rankingInventory,published,calibratedFixture:()=>structuredClone(candidate)};

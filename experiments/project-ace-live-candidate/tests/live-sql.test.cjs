'use strict';
const {spawnSync}=require('node:child_process'),assert=require('node:assert/strict'),{tick}=require('../worker/live-worker.cjs'),core=require('../worker/worker-core.cjs');
const id=n=>`00000000-0000-4000-8000-0000000000${String(n).padStart(2,'0')}`;
const match=id(9),p1=id(1),p2=id(2),u1=id(11),u2=id(12),other=id(10);
function sql(s,role='postgres',uid=null,bad=false,fail=false){const input=`SET ROLE ${role};\n${uid?`SET request.jwt.claim.sub='${uid}';`:''}\n${fail?`SET ace_fixture.fail_settlement='yes';`:''}\n${s}\n`;const r=spawnSync(process.env.ACE_LOCAL_PSQL,['-X','-qAt','-v','ON_ERROR_STOP=1'],{input,encoding:'utf8',env:process.env,maxBuffer:16*1024*1024});if(bad){assert(r.status!==0,'Expected SQL denial');return r.stderr;}if(r.status!==0)throw Error(r.stderr||'psql failure');return r.stdout.trim();}
const lit=v=>v===null?'NULL':"'"+String(v).replaceAll("'","''")+"'";
const json=v=>v===null?'NULL':lit(JSON.stringify(v))+'::jsonb';
const parse=s=>s?JSON.parse(s):null;
const rpc=async(name,a,fail=false)=>{const head=[lit(a.p_match_id),lit(a.p_token),a.p_expected_revision,lit(a.p_expected_digest)];let args=name==='ace_live_claim_v1'?'':name==='ace_live_commit_v1'?[...head,json(a.p_checkpoint),json(a.p_projection)].join(','):head.join(',');return parse(sql(`SELECT public.${name}(${args});`,'service_role',null,false,fail));};
const get=(uid=u1,role='authenticated')=>parse(sql(`SELECT public.ace_live_get_v1('${match}');`,role,uid));
const coach=(uid,p,rev,patch,bad=false)=>sql(`SELECT public.ace_live_coach_v1('${match}','${p}',${rev},${json(patch)});`,'authenticated',uid,bad);
const advanceClock=()=>sql(`UPDATE ace_runtime_private.live_jobs SET reveal_at=clock_timestamp()-interval '2 seconds',next_at=clock_timestamp()-interval '1 second' WHERE match_id='${match}';`);
const cp=()=>parse(sql(`SELECT checkpoint FROM ace_runtime_private.live_jobs WHERE match_id='${match}';`));
async function main(){
 assert.match(sql(`SELECT public.ace_live_claim_v1();`,'anon',null,true),/permission denied/i);
 assert.match(sql(`SELECT public.ace_live_claim_v1();`,'authenticated',u1,true),/permission denied/i);
 assert.match(sql(`SELECT * FROM ace_runtime_private.live_jobs;`,'service_role',null,true),/permission denied/i);
 assert.match(sql(`SELECT public.ace_live_get_v1('${match}');`,'anon',null,true),/permission denied/i);
 assert.equal(sql(`SELECT admission_enabled FROM ace_runtime_private.live_control`),'f');
 sql(`INSERT INTO ace_runtime_private.live_selection VALUES('${match}');`);
 assert.match(sql(`SELECT public.prepare_tournament_match_simulation_core_v1('${match}');`,'postgres',null,true),/Fixture Legacy simulator reached/);
 assert.equal(sql(`SELECT count(*) FROM ace_runtime_private.live_jobs`),'0');
 sql(`UPDATE ace_runtime_private.live_control SET admission_enabled=true;`);
 assert.equal(parse(sql(`SELECT public.prepare_tournament_match_simulation_core_v1('${match}');`)).status,'ace_worker_unavailable');
 assert.equal(await rpc('ace_live_claim_v1',{}),null);
 // Anonymous participants remain with Legacy even when selected.
 sql(`UPDATE auth.users SET is_anonymous=true WHERE id='${u1}';`);
 assert.equal(sql(`SELECT ace_runtime_private.is_selected('${match}');`),'f');
 assert.match(sql(`SELECT public.prepare_tournament_match_simulation_core_v1('${match}');`,'postgres',null,true),/Fixture Legacy simulator reached/);
 sql(`UPDATE auth.users SET is_anonymous=false WHERE id='${u1}';`);
 assert.equal(parse(sql(`SELECT public.prepare_tournament_match_simulation_core_v1('${match}');`)).status,'ace_admitted');
 assert.equal(sql(`SELECT status FROM tournament_matches WHERE id='${match}'`),'in_progress');
 assert.equal(sql(`SELECT count(*) FROM tournament_match_simulations`),'0');
 assert.match(sql(`INSERT INTO tournament_match_simulations(match_id,engine_version) VALUES('${match}','legacy');`,'postgres',null,true),/Ace owns this match/);
 assert.match(sql(`UPDATE tournament_matches SET status='completed' WHERE id='${match}';`,'postgres',null,true),/Cannot alter active Ace match/);
 sql(`INSERT INTO public.tournament_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,player1_id,player2_id,status) VALUES('${other}','${id(5)}',1,'semifinal',2,4,3,5,600,1,'${p1}','${id(6)}','scheduled');`);
 assert.equal(parse(sql(`SELECT public.ensure_safe_singles_start_v1('${other}',20*86400+600*60);`)).reason,'active_ace_conflict');
 let a=await rpc('ace_live_claim_v1',{});assert(a);assert.equal(await rpc('ace_live_claim_v1',{}),null);
 sql(`UPDATE ace_runtime_private.live_jobs SET lease_until=clock_timestamp()-interval '1 second' WHERE match_id='${match}';`);
 let b=await rpc('ace_live_claim_v1',{});assert.notEqual(a.lease_token,b.lease_token);
 assert.match(sql(`SELECT public.ace_live_commit_v1('${match}','${a.lease_token}',-1,NULL,'{}',NULL);`,'service_role',null,true),/Stale or invalid Ace lease/);
 sql(`UPDATE ace_runtime_private.live_jobs SET lease_until=clock_timestamp()-interval '1 second' WHERE match_id='${match}';`);
 assert.equal((await tick(rpc)).revision,0);let state=get();assert.equal(state.revision,0);assert.equal(state.own_side,0);assert.equal(state.coaching_open,true);assert.equal(get(u2).own_side,1);assert.equal(get(id(13)).own_side,null);
 // A valid guest spectator is allowed; expired or nonexistent accounts are denied.
 sql(`UPDATE auth.users SET is_anonymous=true WHERE id='${id(13)}'; INSERT INTO control_center_private.tennis_guest_trials_v1(user_id,expires_at) VALUES('${id(13)}',now()+interval '1 day');`);
 assert.equal(get(id(13)).own_side,null);
 sql(`UPDATE control_center_private.tennis_guest_trials_v1 SET expires_at=now()-interval '1 day' WHERE user_id='${id(13)}';`);
 assert.match(sql(`SELECT public.ace_live_get_v1('${match}');`,'authenticated',id(13),true),/Guest trial expired/);
 assert.match(coach(id(13),p1,0,{risk:'Aggressive'},true),/Guest trial expired/);
 assert.match(sql(`SELECT public.ace_live_get_v1('${match}');`,'authenticated',id(99),true),/Account no longer exists/);
 assert.match(coach(u2,p1,0,{risk:'Aggressive'},true),/Not player owner/);
 assert.match(coach(u1,p1,0,{risk:'bogus'},true),/Invalid tactic/);
 assert.equal(parse(coach(u1,p1,0,{risk:'Aggressive'})).status,'accepted');
 assert.equal(parse(coach(u1,p1,0,{serve:'Power serving'})).status,'accepted');
 assert.deepEqual(parse(sql(`SELECT patch FROM ace_runtime_private.live_coaching WHERE match_id='${match}' AND revision=0 AND side=0;`)),{risk:'Aggressive',serve:'Power serving'});
 // Visibility gate: no analyst means no numerical opponent profile, even over RPC.
 const insights=(uid=u1,role='authenticated',bad=false)=>sql(`SELECT public.ace_live_insights_v1('${match}');`,role,uid,bad);
 assert.match(insights(null,'anon',true),/permission denied/i);
 assert.match(insights(id(13),'authenticated',true),/Guest trial expired/);
 let info=parse(insights());assert.equal(info.visible_points,0);assert.equal(info.players[0].visibility,'own');assert.equal(info.players[1].visibility,'observed');assert.deepEqual(info.players[1].skills,{});assert.equal(info.players[1].fatigue_range,null);
 assert.equal(parse(insights(u2)).players[1].visibility,'own');
 sql(`INSERT INTO public.staff_members VALUES('${id(30)}',90); INSERT INTO public.player_staff_contracts(player_id,staff_id,role,status) VALUES('${p1}','${id(30)}','performance_analyst','active'); INSERT INTO public.player_opponent_scouting_tasks VALUES('${p1}','${p2}','${match}','${id(30)}',20*86400+36000-86400);`);
 info=parse(insights());assert.equal(info.players[1].visibility,'scouted');assert.equal(info.players[1].scouting_confidence,90);assert.equal(typeof info.players[1].skills.serve.min,'number');assert.equal(typeof info.players[1].skills.serve.max,'number');assert.equal(info.players[1].fatigue,undefined);
 sql(`UPDATE public.player_staff_contracts SET status='inactive'; UPDATE auth.users SET is_anonymous=false WHERE id='${id(13)}';`);
 assert.deepEqual(parse(insights(id(13))).players,[]);
 const initial=cp(),expected=core.advance(initial,initial,[{side:0,patch:{risk:'Aggressive',serve:'Power serving'}}]);
 advanceClock();assert.equal((await tick(rpc)).revision,1);assert.deepEqual(cp(),expected);
 // Ace's health predicate distinguishes healthy active jobs, stalled workers and Legacy rows.
 assert.equal(sql(`SELECT ace_runtime_private.active_match_overdue('${match}');`),'f');
 assert.equal(sql(`SELECT ace_runtime_private.active_match_overdue('${other}') IS NULL;`),'t');
 sql(`UPDATE ace_runtime_private.live_control SET worker_seen_at=now()-interval '61 seconds';`);
 assert.equal(sql(`SELECT ace_runtime_private.active_match_overdue('${match}');`),'t');
 sql(`UPDATE ace_runtime_private.live_control SET worker_seen_at=now();`);
 sql(`UPDATE ace_runtime_private.live_jobs SET next_at=now()-interval '6 minutes' WHERE match_id='${match}';`);
 assert.equal(sql(`SELECT ace_runtime_private.active_match_overdue('${match}');`),'t');
 sql(`UPDATE ace_runtime_private.live_jobs SET next_at=reveal_at+interval '8 seconds' WHERE match_id='${match}';`);
 state=get();assert.equal(state.revision,0);assert.equal(state.visible_total_points,0);assert.equal(state.recent_points.length,0);assert.equal(state.coaching_open,false);
 // Simulate real elapsed time without waiting; one point becomes visible while the game stays unrevealed.
 sql(`UPDATE ace_runtime_private.live_jobs SET reveal_at=clock_timestamp()+make_interval(secs=>((checkpoint->'state'->>'totalPoints')::int-1)*5-1),next_at=clock_timestamp()+interval '60 seconds' WHERE match_id='${match}';`);
 state=get();assert.equal(state.visible_total_points,1);assert.equal(state.recent_points.length,1);assert(!('probability' in state.recent_points[0]));assert(!('conditions' in state.recent_points[0]));
 const one=parse(insights());assert.equal(one.visible_points,1);assert.equal(one.stats[0].points+one.stats[1].points,1);
 const first=cp().state.events.find(e=>e.kind==='point');assert.equal(one.players[0].fatigue,Math.round(first.conditions[0].fatigue*10)/10);
 assert.deepEqual(one.players[1].skills,{});assert(!JSON.stringify(one).includes('probability'));
 assert.match(coach(u1,p1,0,{risk:'Safe'},true),/Coaching window closed/);
 // A physical clock pause freezes already-generated but unrevealed points.
 sql(`UPDATE public.game_clock SET is_paused=true WHERE id=1;`);
 assert.equal(sql(`SELECT ace_runtime_private.active_match_overdue('${match}');`),'f');
 const frozen=get();
 assert.equal(frozen.clock_paused,true);assert.equal(frozen.coaching_open,false);
 assert.equal(await rpc('ace_live_claim_v1',{}),null);
 assert.match(sql(`UPDATE public.game_clock SET season=2 WHERE id=1;`,'postgres',null,true),/Drain active Ace matches/);
 sql('SELECT pg_sleep(5.2);');
 const stillFrozen=get();assert.equal(stillFrozen.visible_total_points,frozen.visible_total_points);assert.deepEqual(stillFrozen.recent_points,frozen.recent_points);
 sql(`UPDATE public.game_clock SET is_paused=false WHERE id=1;`);
 const resumed=get();assert.equal(resumed.clock_paused,false);assert.equal(resumed.visible_total_points,frozen.visible_total_points);
 assert.equal(sql(`SELECT clock_paused_at IS NULL FROM ace_runtime_private.live_jobs WHERE match_id='${match}';`),'t');
 // Effective maintenance holds must compose with physical pauses.
 sql(`UPDATE control_center_private.tennis_season_maintenance_control_v1 SET status='active' WHERE id;`);
 const maintenanceFrozen=get();assert.equal(maintenanceFrozen.clock_paused,true);
 assert.equal(maintenanceFrozen.coaching_open,false);
 assert.equal(await rpc('ace_live_claim_v1',{}),null);
 assert.equal(sql(`SELECT ace_runtime_private.active_match_overdue('${match}');`),'f');
 sql(`UPDATE public.game_clock SET is_paused=true WHERE id=1;`);
 sql(`UPDATE control_center_private.tennis_season_maintenance_control_v1 SET status='preseason' WHERE id;`);
 sql(`UPDATE public.game_clock SET is_paused=false WHERE id=1;`);
 assert.equal(get().clock_paused,true);
 assert.equal(get().visible_total_points,maintenanceFrozen.visible_total_points);
 sql(`UPDATE control_center_private.tennis_season_maintenance_control_v1 SET status='off' WHERE id;`);
 assert.equal(get().clock_paused,false);
 // Explicit boundary guard changes also freeze and restore reveal.
 sql(`UPDATE public.season_transition_boundary_guard_v1 SET stop_at_total_seconds=0 WHERE id;`);
 assert.equal(get().clock_paused,true);
 assert.equal(await rpc('ace_live_claim_v1',{}),null);
 sql(`UPDATE public.season_transition_boundary_guard_v1 SET stop_at_total_seconds=31622399 WHERE id;`);
 assert.equal(get().clock_paused,false);
 // Disabled admission drains existing Ace ownership rather than switching engines.
 sql(`UPDATE ace_runtime_private.live_control SET admission_enabled=false;`);
 let r;for(let i=0;i<100;i++){advanceClock();r=await tick(rpc);if(r?.status==='awaiting_settlement')break;}assert.equal(r?.status,'awaiting_settlement');
 assert.equal(sql(`SELECT count(*) FROM tournament_match_simulations`),'0');
 assert.equal(sql(`SELECT count(*) FROM fixture_completions`),'0');
 // At full reveal, both public statistics arrays must equal the official engine projection.
 advanceClock(); const finalLive=parse(insights()), finalCp=cp(), official=core.project(finalCp,finalCp);
 assert.equal(finalLive.visible_points,official.points);
 const statMap={points:'total_points_won',aces:'aces',double_faults:'double_faults',winners:'winners',unforced_errors:'unforced_errors',first_serves_in:'first_serves_in',service_points:'first_serves_total',first_serve_points_won:'first_serve_points_won',second_serve_points_won:'second_serve_points_won',break_points_won:'break_points_won',break_points_total:'break_points_total'};
 for(let side=0;side<2;side++)for(const [key,officialKey] of Object.entries(statMap))assert.equal(finalLive.stats[side][key],official.stats[side][officialKey],`Live statistic parity: ${side} ${key}`);
 assert.equal(finalLive.players[0].fatigue,Math.round(finalCp.state.players[0].fatigue*10)/10);
 assert.deepEqual(finalLive.players[1].skills,{});
 let claim=await rpc('ace_live_claim_v1',{});assert(claim.ready_to_settle);
 const args={p_match_id:match,p_token:claim.lease_token,p_expected_revision:claim.revision,p_expected_digest:claim.checkpoint.sha256};
 sql(`CREATE FUNCTION public.fixture_fail() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.status='completed' AND current_setting('ace_fixture.fail_settlement',true)='yes' THEN RAISE EXCEPTION 'forced settlement failure'; END IF; RETURN NEW; END $$; CREATE TRIGGER fixture_fail AFTER UPDATE ON public.tournament_matches FOR EACH ROW EXECUTE FUNCTION public.fixture_fail();`);
 assert.throws(()=>sql(`SELECT public.ace_live_settle_v1('${match}','${claim.lease_token}',${claim.revision},'${claim.checkpoint.sha256}');`,'service_role',null,false,true),/forced settlement failure/);
 assert.equal(sql(`SELECT status FROM ace_runtime_private.live_jobs WHERE match_id='${match}'`),'active');assert.equal(sql(`SELECT count(*) FROM tournament_match_simulations`),'0');assert.equal(sql(`SELECT count(*) FROM tournament_match_sets`),'0');assert.equal(sql(`SELECT count(*) FROM fixture_completions`),'0');
 assert.equal((await rpc('ace_live_settle_v1',args)).status,'completed');assert.equal((await rpc('ace_live_settle_v1',args)).status,'already_completed');
 assert.equal(sql(`SELECT status FROM tournament_matches WHERE id='${match}'`),'completed');assert.equal(sql(`SELECT count(*) FROM fixture_completions`),'1');assert.equal(sql(`SELECT count(*) FROM tournament_match_player_stats`),'2');assert.equal(sql(`SELECT simulation_status FROM tournament_match_simulations WHERE match_id='${match}'`),'completed');assert.equal(sql(`SELECT count(*) FROM ace_runtime_private.live_coaching`),'0');assert.equal(sql(`SELECT (snapshot IS NULL AND checkpoint IS NULL AND projection IS NULL AND receipt IS NOT NULL) FROM ace_runtime_private.live_jobs WHERE match_id='${match}'`),'t');
 // Both production replay-table triggers are installed unchanged. The ordinary Ace replay must remain immutable.
 assert.match(sql(`UPDATE public.tournament_match_simulations SET total_points=total_points+1 WHERE match_id='${match}';`,'postgres',null,true),/payload is immutable/);
 assert.match(sql(`UPDATE public.tournament_match_simulations SET simulation_status='live' WHERE match_id='${match}';`,'postgres',null,true),/cannot be reopened/);
 assert.equal(sql(`SELECT coalesce((metadata->>'season1_final_8min_replay')::boolean,false) FROM public.tournament_match_simulations WHERE match_id='${match}';`),'f');
 assert.deepEqual(parse(insights()),{status:'complete'});
 assert.equal(get().status,'complete');assert.equal(parse(sql(`SELECT public.ensure_safe_singles_start_v1('${other}',20*86400+600*60);`)).reason,'active_ace_conflict');
 assert.equal(await rpc('ace_live_claim_v1',{}),null);
 console.log(JSON.stringify({status:'PASS',default_disabled:true,worker_heartbeat_gate:true,exclusive_ownership:true,active_and_post_match_rest_guard:true,stale_lease_rejected:true,owner_coaching:true,guest_expiry_gate:true,guest_participants_excluded:true,ace_watchdog_predicate:true,physical_pause_resume:true,effective_maintenance_hold:true,boundary_guard_hold:true,active_season_cutover_blocked:true,coached_checkpoint_exact:true,point_reveal_no_future_leak:true,live_insights_owner_scouting_guest_gate:true,live_stats_official_parity:true,original_finalizer:true,atomic_rollback:true,duplicate_settlement:true,private_checkpoint_purged:true,official_stat_rows:2,production_replay_triggers:true,scope:'disposable PostgreSQL; archived preparation/safe-start/finalizer, structural subset and synthetic resolvers/completion sink'}));
}
main().catch(e=>{console.error(e.stack);process.exitCode=1;});

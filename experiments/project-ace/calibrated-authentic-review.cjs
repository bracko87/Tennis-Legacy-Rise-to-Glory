'use strict';
// Deliberately limited, offline review of operator-supplied minimized captures.
// Hashes and attestations do not authenticate the source or grant data access.
const {evaluate}=require('./authentic-shadow-evidence.cjs'),{digest,validateReviewTactics}=require('./shadow-comparison.cjs');
const check=(v,m)=>{if(!v)throw Error(m)};
const version='ace-calibrated-review-0.7';
const profile='calibrated-v2-ai-neutral',capturedProfile='calibrated-v2-ai-captured';
const route=Object.freeze({
 'public.process_due_match_engine_v1()':'9e65130a947e3d51c213c15006a46a93',
 'public.prepare_tournament_match_simulation_v1(uuid)':'4533c07b27930a802f2afc7bf1f662e3',
 'public.prepare_tournament_match_simulation_core_v1(uuid)':'fbb42e4e1057e8a5d8b5386f3447bf8f',
 'public.simulate_tournament_match_v2(uuid, text)':'3abe9a80e7727ca6f511ed1c753991c5',
 'public.simulate_tournament_match_raw_v2(uuid, text)':'d3865eaad31aa7d6a04efd0bf07e2f49',
 'public.get_match_engine_profile_v1(uuid, text)':'960191b42c49555d2b7bb95d37b2279c',
 'public.get_match_engine_profile_for_match_v2(uuid, text, uuid)':'d322a5fd1325beb32776f59ac5866f7c',
 'public.calculate_tournament_match_weather_v1(uuid)':'c4d79e8653fa3a3946baf97f2f05c729',
 'public.get_effective_match_tactic_internal_v2(uuid, uuid)':'27082e48ce74b76b7707b021a81f2633',
 'public.get_player_active_injury_effects_v1(uuid, integer)':'681ef56fb020142c31c5c9f4ed603979'
});
const sha=x=>typeof x==='string'&&/^[a-f0-9]{64}$/.test(x);
const stamp=x=>typeof x==='string'&&Number.isFinite(Date.parse(x))&&new Date(x).toISOString()===x;
const token=(x,p)=>typeof x==='string'&&new RegExp('^'+p+'-[a-f0-9]{32}$').test(x);
const exact=(x,keys)=>{check(x&&typeof x==='object'&&!Array.isArray(x)&&Object.keys(x).sort().join('|')===keys.split(' ').sort().join('|'),'Unexpected or missing minimized field');};
const subset=(x,keys)=>{check(x&&typeof x==='object'&&!Array.isArray(x)&&Object.keys(x).every(k=>keys.split(' ').includes(k)),'Unexpected minimized field');};
const stats='aces double_faults first_serves_in first_serves_total first_serve_points_won first_serve_points_played second_serve_points_won second_serve_points_played break_points_won break_points_total winners unforced_errors total_points_won';
const setFields='set_number player1_games player2_games player1_tiebreak_points player2_tiebreak_points status';
const skills='player_id serve forehand backhand return_skill volley slice drop_shot lob smash fitness stamina recovery movement fatigue sharpness morale confidence focus preferred_surface playing_style';
function validateCase(c,reviewProfile=profile){
 check([profile,capturedProfile].includes(reviewProfile),'Unknown calibrated review scope');
 const active=reviewProfile===capturedProfile;
 exact(c,'input capture link cohort focal_player_id scope');
 const {input:i,capture:a,link:l,scope:s}=c;
 check(i?.ace_version===version&&a?.simulation?.engine_version==='base-v2.0','Calibrated 0.7 / reviewed Legacy V2 pair required');
 exact(i,'schema match_id competition_id source_revision player_ids seed ace_version snapshot format input_sha256');
 exact(i.format,'surface best_of world draw_type');
 check(token(i.match_id,'m')&&token(i.competition_id,'c')&&Array.isArray(i.player_ids)&&i.player_ids.length===2&&i.player_ids.every(x=>token(x,'p')),'Pseudonymous identifiers required');
 check(i.player_ids.includes(c.focal_player_id),'Explicit focal designation required');
 check(typeof c.cohort==='string'&&/^[a-zA-Z0-9_-]{1,60}$/.test(c.cohort),'Minimized cohort label required');
 const x=i.snapshot;
 exact(x,'schema match players weather'+(active?' review_tactics':''));
 if(active)validateReviewTactics(x.review_tactics,i.ace_version);
 exact(x.match,'status surface world category_code draw_type tournament_name city country_code round_label scheduled_season_week scheduled_day scheduled_start_minute court_number');
 check(x.match.tournament_name==='Review tournament'&&x.match.city==='Review city'&&x.match.country_code==='XX','Minimized tournament labels required');
 check(/^[A-Za-z0-9_-]{1,60}$/.test(x.match.category_code)&&/^[A-Za-z0-9 _-]{1,60}$/.test(x.match.round_label),'Invalid category or round label');
 exact(x.weather,'environment temperatureC windKmh precipitation');
 check(Array.isArray(x.players)&&x.players.length===2,'Two players required');
 x.players.forEach((p,j)=>{
  exact(p,'player skills equipment');exact(p.player,'id first_name last_name playing_hand');exact(p.skills,skills);
  check(p.player.id===i.player_ids[j]&&p.skills.player_id===i.player_ids[j]&&p.player.first_name==='Review'&&p.player.last_name==='Player '+(j+1)&&p.equipment==='standard','Minimized standard AI player required');
 });
 exact(a,'schema restore_id match simulation sets stats routines');
 exact(a.match,'id competition_id player1_id player2_id winner_id status started_at completed_at actual_duration_minutes completion_reason draw_type round_label scheduled_season_week scheduled_day scheduled_start_minute court_number'+(Object.hasOwn(a.match,'round_number')?' round_number':''));
 exact(a.simulation,'match_id engine_version engine_seed simulation_status final_winner_id total_games total_points sets_payload player1_stats player2_stats'+(Object.hasOwn(a.simulation,'replay_duration_seconds')?' replay_duration_seconds':''));
 // Raw seed is needed for evidence consistency; hash-like seed labels only,
 // not arbitrary text or account identifiers. The operator must preserve it.
 check(typeof a.simulation.engine_seed==='string'&&/^[a-zA-Z0-9:_-]{1,120}$/.test(a.simulation.engine_seed),'Invalid reviewed Legacy seed');
 for(const z of a.sets)exact(z,setFields);
 for(const z of a.simulation.sets_payload)subset(z,setFields);
 for(const z of a.stats)exact(z,'player_id '+stats);
 exact(a.simulation.player1_stats,stats);exact(a.simulation.player2_stats,stats);
 check(Array.isArray(a.routines)&&a.routines.length<=80,'Invalid routine inventory');
 const found=new Map();
 for(const r of a.routines){exact(r,'signature definition_md5');check(typeof r.signature==='string'&&/^public\.[a-z0-9_]+\([a-z0-9_, ]*\)$/.test(r.signature)&&/^[a-f0-9]{32}$/.test(r.definition_md5)&&!found.has(r.signature),'Invalid routine fingerprint');found.set(r.signature,r.definition_md5);}
 for(const [k,h] of Object.entries(route))check(found.get(k)===h,'Reviewed V2 routine fingerprint missing or changed');
 exact(l,'schema input_sha256 capture_sha256 restore_id legacy_engine_seed routine_inventory_sha256 pre_match_capture_attested restored_catalog_sha256 reference_catalog_sha256 scope_sha256');
 exact(s,'schema source_kind ai_only_attested standard_equipment_attested no_active_injury_effects_attested no_staff_effects_attested frozen_before_execution_attested pre_match_captured_at pre_match_evidence_sha256'+(active?' captured_tactics_attested tactic_sources tactic_presets':' neutral_tactics_attested'));
 check(s.schema==='ace-calibrated-prematch-scope-v1'&&s.source_kind==='approved-private-restore'&&['ai_only_attested',active?'captured_tactics_attested':'neutral_tactics_attested','standard_equipment_attested','no_active_injury_effects_attested','no_staff_effects_attested','frozen_before_execution_attested'].every(k=>s[k]===true),'Unsupported or unattested prematch scope');
 if(active){
  check(Array.isArray(s.tactic_sources)&&s.tactic_sources.length===2&&s.tactic_sources.every(x=>x==='ai_automatic'),'Captured automatic AI tactic sources required');
  check(Array.isArray(s.tactic_presets)&&s.tactic_presets.length===2&&s.tactic_presets.every(x=>['Balanced','Attack','Counterpunch','Serve + 1','Defensive / Grind','Net Attack'].includes(x)),'Explicit captured tactic presets required');
 }
 check(stamp(s.pre_match_captured_at)&&stamp(a.match.started_at)&&Date.parse(s.pre_match_captured_at)<=Date.parse(a.match.started_at)&&sha(s.pre_match_evidence_sha256)&&l.scope_sha256===digest(s),'Prematch time or scope linkage mismatch');
 return {input_sha256:i.input_sha256,capture_sha256:l.capture_sha256,link_sha256:digest(l),scope_sha256:l.scope_sha256,cohort:c.cohort,focal_player_id:c.focal_player_id};
}
function evaluateCalibrated(args,authorization,reviewProfile=profile){
 check([profile,capturedProfile].includes(reviewProfile),'Unknown calibrated review scope');
 exact(authorization,'schema approval_reference scope restore_id case_manifest_sha256 retention_until');
 check(authorization.schema==='ace-calibrated-review-authorization-v1'&&authorization.scope===reviewProfile&&authorization.restore_id===args.restore_id&&/^[A-Za-z0-9_-]{1,80}$/.test(authorization.approval_reference)&&stamp(authorization.retention_until)&&Date.parse(authorization.retention_until)>Date.now(),'Explicit unexpired private review authorization record required');
 check(Array.isArray(args.cases)&&args.cases.length>0&&args.cases.length<=10000,'Invalid case inventory');
 check(args.cases.every(c=>c.capture?.restore_id===args.restore_id),'Restore identity mismatch');
 const manifest=args.cases.map(c=>validateCase(c,reviewProfile));
 check(authorization.case_manifest_sha256===digest(manifest),'Authorization inventory mismatch');
 const r=evaluate(args);
 return {...r,review_profile:reviewProfile,authorization_record_sha256:digest(authorization),source_authenticated:false,activation_authorized:false,production_ready:false,limitations:[...(r.limitations??[]),'AI-only standard-equipment cohort; '+(reviewProfile===capturedProfile?'captured tactics':'neutral tactics')+'; all source scope and authorization claims require independent operator verification','Pseudonymization is not anonymization; private retention and deletion required','No real player-data access, extraction or release authority granted by this validator']};
}
module.exports={evaluateCalibrated,validateCase,route,profile,capturedProfile,version};

'use strict';
const assert=require('node:assert/strict'),crypto=require('node:crypto'),{inspect}=require('./restored-schema-gate.cjs'),c=require('./restored-schema-contract.json'),{freeze,simulate,digest}=require('./shadow-comparison.cjs'),raw=require('./sample-legacy-snapshot.json'),{evaluate}=require('./authentic-shadow-evidence.cjs');
const roles=c.roles,grants=Object.fromEntries(roles.map(r=>[r,{select:false,insert:false,update:false,delete:false,truncate:false}]));
const catalog={schema:'ace-restored-catalog-v1',server_major:'16',roles,tables:Object.entries(c.tables).map(([name,cols])=>({name,columns:cols.map(name=>({name,type:'text'})),grants})),routines:c.routines.map(x=>({name:x.split('(')[0],signature:x.includes('(')?x:x+'()',hash:'0'.repeat(32),execute:Object.fromEntries(roles.map(r=>[r,r==='service_role']))})),triggers:[],policies:[],migration_history:[{version:'20261120',name:'fixture'}],has_history:true,has_cron:true,cron:[{name:'game',schedule:'* * * * *',active:false}]};
function pack(s,mode,label){const bytes=Buffer.from(JSON.stringify(s));return [bytes,{schema:'ace-catalog-receipt-v1',mode,source_label:label,captured_at:'2026-11-27T00:00:00.000Z',sha256:crypto.createHash('sha256').update(bytes).digest('hex'),issues:inspect(s),production_ready:false,provenance:'operator_supplied_not_authenticated'}];}

const clone=x=>JSON.parse(JSON.stringify(x));
const input=freeze({match_id:'synthetic-m',competition_id:'synthetic-c',source_revision:0,snapshot:raw,seed:321});
const a=simulate(input);
const sets=a.sets.map((x,i)=>({set_number:i+1,player1_games:x.games[0],player2_games:x.games[1],player1_tiebreak_points:x.tiebreak?.[0]??null,player2_tiebreak_points:x.tiebreak?.[1]??null,status:'completed'}));
const capture={schema:'ace-legacy-shadow-capture-v1',restore_id:'synthetic-restore',match:{id:input.match_id,competition_id:input.competition_id,player1_id:input.player_ids[0],player2_id:input.player_ids[1],winner_id:a.winner_id,status:'completed',completion_reason:null,actual_duration_minutes:a.actual_duration_minutes,started_at:'2026-01-01T10:00:00Z',completed_at:'2026-01-01T13:00:00Z',...Object.fromEntries(['draw_type','round_label','scheduled_season_week','scheduled_day','scheduled_start_minute','court_number'].map(k=>[k,raw.match[k]]))},simulation:{match_id:input.match_id,engine_version:'synthetic-control',engine_seed:'fixture-seed',simulation_status:'completed',final_winner_id:a.winner_id,total_games:a.sets.reduce((n,x)=>n+x.games[0]+x.games[1],0),total_points:a.stats.reduce((n,x)=>n+x.total_points_won,0),sets_payload:clone(sets),player1_stats:a.stats[0],player2_stats:a.stats[1]},sets,stats:a.stats.map((x,i)=>({player_id:input.player_ids[i],...x})),routines:['simulate_tournament_match_v1','prepare_tournament_match_simulation_v1','finalize_match_replay_v1','get_match_engine_profile_v1','simulated_tennis_duration_minutes_v1'].map(x=>({signature:'public.'+x+'(uuid)',definition_md5:'a'.repeat(32)}))};
const link=c=>({schema:'ace-legacy-shadow-link-v1',input_sha256:input.input_sha256,capture_sha256:digest(c),restore_id:c.restore_id,legacy_engine_seed:c.simulation.engine_seed,routine_inventory_sha256:digest(c.routines),pre_match_capture_attested:true});

capture.simulation.engine_version='fixture-legacy-control';
for(const x of capture.routines){const existing=catalog.routines.find(r=>r.signature===x.signature);if(existing)existing.hash=x.definition_md5;else catalog.routines.push({name:x.signature.split('(')[0],signature:x.signature,hash:x.definition_md5,execute:Object.fromEntries(roles.map(r=>[r,r==='service_role']))});}
const bundle=(s,mode,label)=>{const [bytes,receipt]=pack(s,mode,label);return {bytes,receipt};};
const restore=bundle(catalog,'restore','restore'),reference=bundle(catalog,'reference','reference');
const entry={input,capture,link:{...link(capture),restored_catalog_sha256:restore.receipt.sha256,reference_catalog_sha256:reference.receipt.sha256},cohort:'fixture'};
const args={restore,reference,restore_id:capture.restore_id,cases:[entry]};
const result=evaluate(args);assert.equal(result.status,'linked_cohort_review_only');assert.equal(result.cohort.paired_matches,1);assert.equal(result.production_ready,false);assert.equal(result.legacy_authority_verified,false);
assert.throws(()=>evaluate({...args,cases:[entry,entry]}),/Duplicate/);
assert.throws(()=>evaluate({...args,restore_id:'other'}),/Restore identity/);
assert.throws(()=>evaluate({...args,cases:[{...entry,link:{...entry.link,restored_catalog_sha256:'bad'}}]}),/Catalog linkage/);
const changed=clone(capture);changed.routines[0].definition_md5='b'.repeat(32);
assert.throws(()=>evaluate({...args,cases:[{...entry,capture:changed,link:{...entry.link,...link(changed)}}]}),/fingerprint mismatch/);
const synthetic=clone(capture);synthetic.simulation.engine_version='synthetic-control';
assert.throws(()=>evaluate({...args,cases:[{...entry,capture:synthetic}]}),/Synthetic/);
const drift=clone(catalog);drift.routines[0].hash='f'.repeat(32);
assert.equal(evaluate({...args,restore:bundle(drift,'restore','restore')}).status,'blocked_catalog_review');
console.log('PASS linked catalog and capture cohort, tampering, duplicate, synthetic-label and schema drift rejection (synthetic fixture only)');

const fs=require('node:fs'),os=require('node:os'),path=require('node:path'),{load}=require('./authentic-shadow-package.cjs');
const dir=fs.mkdtempSync(path.join(os.tmpdir(),'ace-shadow-package-'));
try{
 const put=(name,value)=>{const bytes=Buffer.isBuffer(value)?value:Buffer.from(JSON.stringify(value));fs.writeFileSync(path.join(dir,name),bytes);return {file:name,sha256:crypto.createHash('sha256').update(bytes).digest('hex')};};
 const manifest={schema:'ace-shadow-package-v1',review_only:true,restore_id:capture.restore_id,restore:{catalog:put('restore.json',restore.bytes),receipt:put('restore-receipt.json',restore.receipt)},reference:{catalog:put('reference.json',reference.bytes),receipt:put('reference-receipt.json',reference.receipt)},cases:[put('case-1.json',entry)]};
 const save=()=>put('manifest.json',manifest);save();
 assert.equal(load(dir).status,'linked_cohort_review_only');
 const rawManifest=Buffer.from(JSON.stringify(manifest,null,2)+'\n');fs.writeFileSync(path.join(dir,'manifest.json'),rawManifest);
 assert.equal(load(dir).package_manifest_sha256,crypto.createHash('sha256').update(rawManifest).digest('hex'));
 manifest.cases[0].sha256=null;save();assert.throws(()=>load(dir),/descriptor hash/);
 manifest.cases=[put('case-1.json',entry)];save();
 fs.appendFileSync(path.join(dir,'case-1.json'),' ');
 assert.throws(()=>load(dir),/integrity/);
 manifest.cases=[put('case-1.json',entry)];save();
 manifest.cases[0].file='../case-1.json';save();assert.throws(()=>load(dir),/filename/);
 manifest.cases=[put('case-1.json',entry),put('case-1.json',entry)];save();assert.throws(()=>load(dir),/Duplicate package filename/);
 manifest.cases=[put('case-1.json',entry)];save();
 if(process.platform!=='win32'){fs.renameSync(path.join(dir,'case-1.json'),path.join(dir,'original.json'));fs.symlinkSync('original.json',path.join(dir,'case-1.json'));assert.throws(()=>load(dir));}
 console.log('PASS offline evidence package ingestion, raw file integrity, traversal, duplicate files and symlink rejection');
}finally{fs.rmSync(dir,{recursive:true,force:true});}

const multi=clone(capture);multi.routines[0].signature='public.simulate_tournament_match_v1(uuid, text)';
const multiCatalog=clone(catalog);multiCatalog.routines.push({name:'public.simulate_tournament_match_v1',signature:multi.routines[0].signature,hash:multi.routines[0].definition_md5,execute:Object.fromEntries(roles.map(r=>[r,r==='service_role']))});
const mr=bundle(multiCatalog,'restore','multi-restore'),mf=bundle(multiCatalog,'reference','multi-reference');
const me={...entry,capture:multi,link:{...link(multi),restored_catalog_sha256:mr.receipt.sha256,reference_catalog_sha256:mf.receipt.sha256}};
assert.equal(evaluate({restore:mr,reference:mf,restore_id:multi.restore_id,cases:[me]}).status,'linked_cohort_review_only');
console.log('PASS catalog-consistent multiargument routine fingerprint and mandatory raw package hashes');

const calibrated=require('./calibrated-authentic-review.cjs');
const px=clone(raw);px.match.tournament_name='Review tournament';px.match.city='Review city';px.match.country_code='XX';px.weather={environment:'indoor',temperatureC:21,windKmh:0,precipitation:'none'};
px.players.forEach((p,j)=>{p.player.id='p-'+String(j+1).repeat(32);p.player.first_name='Review';p.player.last_name='Player '+(j+1);p.skills.player_id=p.player.id;p.equipment='standard';});
px.players[0].skills.lob=0;
const ci=freeze({match_id:'m-'+'a'.repeat(32),competition_id:'c-'+'b'.repeat(32),source_revision:0,snapshot:px,seed:55,ace_version:calibrated.version});
const cr=simulate(ci),cc=clone(capture);
cc.match={...cc.match,id:ci.match_id,competition_id:ci.competition_id,player1_id:ci.player_ids[0],player2_id:ci.player_ids[1],winner_id:cr.winner_id,actual_duration_minutes:cr.actual_duration_minutes,started_at:'2026-01-01T10:00:00.000Z',completed_at:'2026-01-01T13:00:00.000Z'};
cc.sets=cr.sets.map((x,j)=>({set_number:j+1,player1_games:x.games[0],player2_games:x.games[1],player1_tiebreak_points:x.tiebreak?.[0]??null,player2_tiebreak_points:x.tiebreak?.[1]??null,status:'completed'}));
cc.stats=cr.stats.map((x,j)=>({player_id:ci.player_ids[j],...x}));
cc.simulation={...cc.simulation,match_id:ci.match_id,engine_version:'base-v2.0',final_winner_id:cr.winner_id,total_games:cr.sets.reduce((n,x)=>n+x.games[0]+x.games[1],0),total_points:cr.stats.reduce((n,x)=>n+x.total_points_won,0),sets_payload:clone(cc.sets),player1_stats:cr.stats[0],player2_stats:cr.stats[1]};
const routeMap=new Map(cc.routines.map(x=>[x.signature,x.definition_md5]));
for(const [signature,hash] of Object.entries(calibrated.route))routeMap.set(signature,hash);
cc.routines=[...routeMap].map(([signature,definition_md5])=>({signature,definition_md5}));
const cat=clone(catalog);
for(const x of cc.routines){const r=cat.routines.find(y=>y.signature===x.signature);if(r)r.hash=x.definition_md5;else cat.routines.push({name:x.signature.split('(')[0],signature:x.signature,hash:x.definition_md5,execute:Object.fromEntries(roles.map(r=>[r,r==='service_role']))});}
const ar=bundle(cat,'restore','calibrated-restore'),af=bundle(cat,'reference','calibrated-reference');
const scope={schema:'ace-calibrated-prematch-scope-v1',source_kind:'approved-private-restore',ai_only_attested:true,neutral_tactics_attested:true,standard_equipment_attested:true,no_active_injury_effects_attested:true,no_staff_effects_attested:true,frozen_before_execution_attested:true,pre_match_captured_at:'2026-01-01T09:00:00.000Z',pre_match_evidence_sha256:'a'.repeat(64)};
const ce={input:ci,capture:cc,scope,cohort:'synthetic-fixture',focal_player_id:ci.player_ids[0],link:{...link(cc),input_sha256:ci.input_sha256,scope_sha256:digest(scope),restored_catalog_sha256:ar.receipt.sha256,reference_catalog_sha256:af.receipt.sha256}};
const ca={restore:ar,reference:af,restore_id:cc.restore_id,cases:[ce]};
const auth={schema:'ace-calibrated-review-authorization-v1',approval_reference:'SYNTHETIC-CI-ONLY',scope:calibrated.profile,restore_id:cc.restore_id,case_manifest_sha256:digest([calibrated.validateCase(ce)]),retention_until:'2099-01-01T00:00:00.000Z'};
const accepted=calibrated.evaluateCalibrated(ca,auth);assert.equal(accepted.status,'linked_cohort_review_only');assert.equal(accepted.production_ready,false);assert.equal(accepted.source_authenticated,false);assert.equal(accepted.activation_authorized,false);assert.equal(accepted.cohort.paired_matches,1);
for(const change of [
 x=>x.input.ace_version='ace-context-0.5',x=>x.capture.simulation.engine_version='base-v1.1',
 x=>x.input.snapshot.players[0].player.first_name='Unredacted',x=>x.input.snapshot.players[0].player.email='fixture@example.invalid',
 x=>x.input.snapshot.players[0].equipment='performance',x=>x.scope.neutral_tactics_attested=false,x=>x.scope.ai_only_attested=false,
 x=>x.scope.pre_match_captured_at='2026-01-01T11:00:00.000Z',x=>x.link.scope_sha256='f'.repeat(64),
 x=>x.capture.routines.find(r=>r.signature==='public.simulate_tournament_match_v2(uuid, text)').definition_md5='f'.repeat(32),
 x=>x.input.player_ids[0]='real-looking-id',x=>x.focal_player_id=null
]){const v=clone(ce);change(v);assert.throws(()=>calibrated.evaluateCalibrated({...ca,cases:[v]},auth));}
assert.throws(()=>calibrated.evaluateCalibrated(ca,{...auth,retention_until:'2000-01-01T00:00:00.000Z'}));
assert.throws(()=>calibrated.evaluateCalibrated(ca,{...auth,case_manifest_sha256:'0'.repeat(64)}));
assert.throws(()=>calibrated.evaluateCalibrated(ca,{}));
const driftCat=clone(cat);driftCat.tables.find(x=>x.name==='public.tournament_matches').grants.authenticated.truncate=true;
const blockedRestore=bundle(driftCat,'restore','blocked-restore');
const blocked=calibrated.evaluateCalibrated({...ca,restore:blockedRestore},auth);
assert.equal(blocked.status,'blocked_catalog_review');assert.equal(blocked.production_ready,false);
console.log('PASS calibrated V2/0.7 minimized package scope, 12 case negative controls, 3 authorization negative controls and preserved catalog security block (synthetic only)');

const aiTactic={approach:'Balanced',rally:'Balanced rallies',serve:'Safe first serve',servePlacement:'Wide',returnGame:'Attack second serve',returnPosition:'Closer',courtPosition:'Normal baseline',target:'Movement',risk:'Balanced'};
const activeInput=freeze({...ci,snapshot:{...ci.snapshot,review_tactics:[aiTactic,{...aiTactic,courtPosition:'Deep baseline'}]}});
const activeScope={...scope,captured_tactics_attested:true,tactic_sources:['ai_automatic','ai_automatic'],tactic_presets:['Balanced','Balanced']};delete activeScope.neutral_tactics_attested;
const activeCase={...ce,input:activeInput,scope:activeScope,link:{...ce.link,input_sha256:activeInput.input_sha256,scope_sha256:digest(activeScope)}};
const activeArgs={...ca,cases:[activeCase]};
const activeAuth={...auth,scope:calibrated.capturedProfile,case_manifest_sha256:digest([calibrated.validateCase(activeCase,calibrated.capturedProfile)])};
const activeReview=calibrated.evaluateCalibrated(activeArgs,activeAuth,calibrated.capturedProfile);
assert.equal(activeReview.status,'linked_cohort_review_only');assert.equal(activeReview.review_profile,calibrated.capturedProfile);assert.equal(activeReview.source_authenticated,false);assert.equal(activeReview.cohort.paired_matches,1);
assert.throws(()=>calibrated.evaluateCalibrated(activeArgs,auth,calibrated.capturedProfile));
assert.throws(()=>calibrated.evaluateCalibrated(activeArgs,activeAuth));
assert.throws(()=>calibrated.evaluateCalibrated(ca,activeAuth,calibrated.capturedProfile));
for(const mutate of [x=>x.scope.tactic_sources[1]='match_override',x=>x.scope.tactic_presets.pop(),x=>x.scope.captured_tactics_attested=false,x=>x.input.snapshot.review_tactics[0].risk='unknown',x=>delete x.input.snapshot.review_tactics[1].target]){
 const bad=clone(activeCase);mutate(bad);assert.throws(()=>calibrated.evaluateCalibrated({...activeArgs,cases:[bad]},activeAuth,calibrated.capturedProfile));
}
const dir7=fs.mkdtempSync(path.join(os.tmpdir(),'ace-shadow-captured-package-'));
try{
 const put=(name,value)=>{const bytes=Buffer.isBuffer(value)?value:Buffer.from(JSON.stringify(value));fs.writeFileSync(path.join(dir7,name),bytes);return {file:name,sha256:crypto.createHash('sha256').update(bytes).digest('hex')};};
 const manifest={schema:'ace-shadow-package-v1',review_only:true,review_profile:calibrated.capturedProfile,authorization:activeAuth,restore_id:cc.restore_id,restore:{catalog:put('restore.json',ar.bytes),receipt:put('restore-receipt.json',ar.receipt)},reference:{catalog:put('reference.json',af.bytes),receipt:put('reference-receipt.json',af.receipt)},cases:[put('case-1.json',activeCase)]};
 put('manifest.json',manifest);assert.equal(load(dir7,{requireCalibrated:true}).review_profile,calibrated.capturedProfile);
 manifest.review_profile=calibrated.profile;put('manifest.json',manifest);assert.throws(()=>load(dir7,{requireCalibrated:true}));
}finally{fs.rmSync(dir7,{recursive:true,force:true});}
console.log('PASS separate captured-AI package scope and authorization binding, cross-scope and malformed tactic rejection (synthetic only)');

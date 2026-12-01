'use strict';
const assert=require('node:assert/strict'),{spawnSync}=require('node:child_process');
function sql(s,role='postgres',bad=false){
 const r=spawnSync(process.env.ACE_LOCAL_PSQL,['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+';\n'+s+'\n',encoding:'utf8',env:process.env});
 if(bad){assert.notEqual(r.status,0);return r.stderr;}
 if(r.status!==0)throw Error(r.stderr||'psql failure');return r.stdout.trim();
}
const claim=(token,role='service_role',bad=false)=>sql("SELECT public.ace_live_hosted_claim_v1('"+token+"');",role,bad);
assert.equal(sql('SELECT ace_runtime_private.enqueue_hosted_tick(false)'),'');
assert.equal(sql('SELECT count(*) FROM net.fixture_requests'),'0');
assert.match(sql('SELECT ace_runtime_private.enqueue_hosted_tick(true)','authenticated',true),/permission denied/i);
assert.match(sql('SELECT * FROM ace_runtime_private.hosted_tick_tickets','service_role',true),/permission denied/i);
assert.match(claim('a'.repeat(64),'anon',true),/permission denied/i);
assert.match(claim('a'.repeat(64),'authenticated',true),/permission denied/i);
const request=()=>sql("SELECT ace_runtime_private.enqueue_hosted_tick(true);");
const latest=()=>sql("SELECT headers->>'x-ace-tick-ticket' FROM net.fixture_requests ORDER BY id DESC LIMIT 1");
assert.ok(request());
const token=latest();assert.match(token,/^[0-9a-f]{64}$/);
assert.equal(sql('SELECT count(*) FROM ace_runtime_private.hosted_tick_tickets'),'1');
assert.equal(sql('SELECT ace_runtime_private.enqueue_hosted_tick(true)'),'');
assert.deepEqual(JSON.parse(claim('b'.repeat(64))),{authorized:false});
assert.deepEqual(JSON.parse(claim(token)),{authorized:true,job:null});
assert.deepEqual(JSON.parse(claim(token)),{authorized:false});
assert.equal(sql('SELECT worker_seen_at IS NOT NULL FROM ace_runtime_private.live_control'),'t');
assert.ok(request());const expired=latest();assert.notEqual(token,expired);
sql("UPDATE ace_runtime_private.hosted_tick_tickets SET expires_at=now()-interval '1 second'");
assert.deepEqual(JSON.parse(claim(expired)),{authorized:false});
assert.ok(request());const blocked=latest();
sql('UPDATE ace_runtime_private.live_control SET admission_enabled=true');
assert.deepEqual(JSON.parse(claim(blocked)),{authorized:false});
assert.match(sql('SELECT ace_runtime_private.enqueue_hosted_tick(true)','postgres',true),/requires a completely idle/);
sql('UPDATE ace_runtime_private.live_control SET admission_enabled=false,worker_seen_at=NULL');
assert.equal(sql('SELECT count(*) FROM ace_runtime_private.hosted_tick_tickets'),'0');
assert.equal(sql('SELECT count(*) FROM ace_runtime_private.live_jobs'),'0');
console.log('PASS: ticket transport is single-use, expires, rejects bad roles and cannot probe active admission.');

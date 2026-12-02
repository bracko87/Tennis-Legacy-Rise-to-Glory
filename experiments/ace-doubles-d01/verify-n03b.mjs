import {spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {tickDoubles} from './doubles-worker.mjs';
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const quote=v=>"'"+String(v).replaceAll("'","''")+"'";
function sql(s,role='postgres',bad=null){
 const p=spawnSync('psql',['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+';\n'+s,encoding:'utf8',maxBuffer:20*1024*1024});
 if(bad){assert.notEqual(p.status,0);assert.match(p.stderr,bad);return;}
 assert.equal(p.status,0,p.stderr);return p.stdout.trim();
}
const call=(name,args=[],role='service_role',bad=null)=>{const r=sql('SELECT '+name+'('+args.join(',')+');',role,bad);return r?JSON.parse(r):null};
const route=m=>call('ace_doubles_review_private.route_due_v1',[quote(id(m))],'postgres');
const claim=()=>call('public.ace_doubles_claim_candidate_v1');
sql("INSERT INTO ace_doubles_review_private.selection VALUES(n03_id(22));");
assert.equal(route(21).status,'completed'); // disabled routes legacy
assert.equal(sql('SELECT count(*) FROM ace_doubles_review_private.jobs;'),'0');
sql("UPDATE ace_doubles_review_private.control SET enabled=true; UPDATE public.n03_clock SET sec=9999;");
assert.equal(route(22).status,'not_due');
sql("UPDATE public.n03_clock SET sec=10000;");
assert.equal(route(22).status,'reserved');
assert.equal(route(22).status,'already_owned');
sql("UPDATE ace_doubles_review_private.control SET enabled=false;");
assert.equal(route(22).status,'already_owned');
assert.equal(sql('SELECT count(*) FROM public.n03_legacy_calls WHERE match_id=n03_id(22);'),'0');
const first=claim();assert(first);assert.equal(claim(),null);
sql("UPDATE ace_doubles_review_private.jobs SET lease_until=now()-interval '1 second';");
const second=claim();assert.notEqual(second.token,first.token);
call('public.ace_doubles_commit_candidate_v1',[quote(id(22)),quote(first.token),"'{}'::jsonb"],'service_role',/invalid or expired lease/i);
sql("UPDATE ace_doubles_review_private.jobs SET lease_until=now()-interval '1 second';");
const rpc=async(name,args)=> name==='ace_doubles_claim_candidate_v1'?claim():call('public.'+name,[quote(args.p_match_id),quote(args.p_token),quote(JSON.stringify(args.p_archive))+'::jsonb']);
assert.equal((await tickDoubles(rpc)).status,'stored');
assert.equal(await tickDoubles(rpc).then(x=>x.status),'idle');
assert.equal(sql("SELECT snapshot='{}'::jsonb FROM ace_doubles_review_private.jobs;"),'t');
call('public.ace_doubles_finish_candidate_v1',[quote(id(22))],'service_role',/not yet finished/i);
sql("UPDATE public.n03_clock SET sec=1000000;");
assert.equal(call('public.ace_doubles_finish_candidate_v1',[quote(id(22))]).status,'completed');
assert.equal(call('public.ace_doubles_finish_candidate_v1',[quote(id(22))]).status,'already_settled');
assert.equal(sql('SELECT count(*) FROM public.n03_appearances;'),'4');
assert.equal(sql('SELECT count(*) FROM public.n03_effect_sink;'),'1');
call('public.ace_doubles_claim_candidate_v1',[],'authenticated',/permission denied/i);
console.log('N03-B isolated routing, lease, worker validation, settlement checks PASS');

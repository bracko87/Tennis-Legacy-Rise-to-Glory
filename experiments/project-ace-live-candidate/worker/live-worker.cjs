'use strict';
const core=require('./worker-core.cjs'),adapter=require('./production-adapter.cjs');
async function tick(rpc){
 const j=await rpc('ace_live_claim_v1',{});if(j===null)return null;
 const args={p_match_id:j.match_id,p_token:j.lease_token,p_expected_revision:j.revision,p_expected_digest:j.checkpoint?.sha256??null};
 if(j.ready_to_settle)return rpc('ace_live_settle_v1',args);
 const cp=j.revision===-1?adapter.start(j.snapshot,{version:j.engine_version??core.VERSION}):core.advance(j.checkpoint,{matchId:j.match_id,revision:j.revision,sha256:j.checkpoint.sha256},j.coaching);
 const projection=cp.state.status==='completed'?adapter.replay(cp,cp):null;
 return rpc('ace_live_commit_v1',{...args,p_checkpoint:cp,p_projection:projection});
}
function connect(){const url=process.env.ACE_LIVE_SUPABASE_URL,key=process.env.ACE_LIVE_SERVICE_ROLE_KEY;
 if(!url||!key||process.env.ACE_LIVE_OPT_IN!=='yes')throw Error('Explicit live worker environment and opt-in required');
 const u=new URL(url);if(u.username||u.password||u.search||u.hash||u.pathname!=='/'||!(u.protocol==='https:'||u.protocol==='http:'&&['127.0.0.1','localhost'].includes(u.hostname)))throw Error('Invalid RPC endpoint');
 return async(name,body)=>{const r=await fetch(new URL('/rest/v1/rpc/'+name,u),{method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(20000),redirect:'error'});if(!r.ok)throw Error(`RPC ${name}: HTTP ${r.status}`);return r.json();};
}
async function main(){const rpc=connect();if(process.argv[2]!=='run')throw Error('Use run under a supervised server process');let stop=false;process.on('SIGINT',()=>{stop=true});process.on('SIGTERM',()=>{stop=true});let failures=0;while(!stop){try{const r=await tick(rpc);if(r?.status==='completed')console.log(JSON.stringify(r));failures=0;}catch(e){console.error(e.message);if(++failures>=5)throw Error('Repeated live worker failure; supervisor intervention required');}await new Promise(r=>setTimeout(r,failures?5000:1000));}}
if(require.main===module)main().catch(e=>{console.error(e.message);process.exitCode=1;});module.exports={tick};

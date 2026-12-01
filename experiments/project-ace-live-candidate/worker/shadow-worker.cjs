'use strict';
const core=require('./worker-core.cjs'),adapter=require('./production-adapter.cjs');
async function tick(rpc){const j=await rpc('ace_shadow_claim_v1',{});if(j===null)return null;
 const cp=j.revision===-1?adapter.start(j.snapshot):core.advance(j.checkpoint,{matchId:j.match_id,revision:j.revision,sha256:j.checkpoint.sha256});
 const projection=cp.state.status==='completed'?adapter.replay(cp,{matchId:cp.matchId,revision:cp.revision,sha256:cp.sha256}):null;
 return rpc('ace_shadow_commit_v1',{p_match_id:j.match_id,p_token:j.lease_token,p_expected_revision:j.revision,p_expected_digest:j.checkpoint?.sha256??null,p_checkpoint:cp,p_projection:projection});
}
function connect(){const url=process.env.ACE_SHADOW_SUPABASE_URL,key=process.env.ACE_SHADOW_SERVICE_ROLE_KEY;
 if(!url||!key||process.env.ACE_SHADOW_OPT_IN!=='yes')throw Error('Explicit shadow environment and opt-in required');
 const u=new URL(url);if(u.username||u.password||u.search||u.hash||u.pathname!=='/'||!(u.protocol==='https:'||u.protocol==='http:'&&['127.0.0.1','localhost'].includes(u.hostname)))throw Error('Invalid RPC endpoint');
 return async(name,body)=>{const r=await fetch(new URL('/rest/v1/rpc/'+name,u),{method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(20000),redirect:'error'});if(!r.ok)throw Error(`RPC ${name}: HTTP ${r.status}`);return r.json();};
}
async function main(){const rpc=connect(),[cmd,id]=process.argv.slice(2);if(cmd==='enqueue'||cmd==='status'){if(!/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(id??''))throw Error('Match UUID required');console.log(JSON.stringify(await rpc(`ace_shadow_${cmd}_v1`,{p_match_id:id})));return;}
 if(cmd!=='drain')throw Error('Use enqueue UUID, drain, or status UUID');for(let i=0;i<512;i++){const r=await tick(rpc);if(r===null)return;if(r.status==='complete')console.log(JSON.stringify(r));}throw Error('Bounded drain limit reached; rerun to continue');}
if(require.main===module)main().catch(e=>{console.error(e.message);process.exitCode=1;});module.exports={tick};

// Candidate-only supervised worker. Do not start without explicit isolated release approval.
import {pathToFileURL} from 'node:url';
import {setTimeout as delay} from 'node:timers/promises';
import {tickVersionedDoubles} from './versioned-doubles-worker.mjs';
const methods=new Set(['ace_doubles_worker_heartbeat_candidate_v1','ace_doubles_watchdog_candidate_v1','ace_doubles_due_settlement_candidate_v1','ace_doubles_finish_candidate_v1','ace_doubles_claim_versioned_candidate_v1','ace_doubles_commit_versioned_candidate_v1']);
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function connect(env=process.env,fetcher=fetch){
 if(env.ACE_DOUBLES_WORKER_OPT_IN!=='yes'||!env.ACE_DOUBLES_SUPABASE_URL||!env.ACE_DOUBLES_SERVICE_ROLE_KEY)throw Error('Explicit doubles worker opt-in and dedicated RPC credentials required');
 const u=new URL(env.ACE_DOUBLES_SUPABASE_URL);
 if(u.username||u.password||u.search||u.hash||u.pathname!=='/'||!(u.protocol==='https:'||u.protocol==='http:'&&['127.0.0.1','localhost','[::1]'].includes(u.hostname)))throw Error('Invalid RPC endpoint');
 const key=env.ACE_DOUBLES_SERVICE_ROLE_KEY;
 return async(name,args={})=>{
  if(!methods.has(name))throw Error('RPC outside doubles worker allowlist');
  let r;try{r=await fetcher(new URL('/rest/v1/rpc/'+name,u),{method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(args),signal:AbortSignal.timeout(10000),redirect:'error'});}catch{throw Error('RPC transport failed: '+name);}
  if(!r.ok)throw Error('RPC failed: '+name+' HTTP '+r.status);
  try{return await r.json();}catch{throw Error('Invalid RPC response: '+name);}
 };
}
export async function cycle(rpc,{stop=()=>false,maxSettlements=25}={}){
 if(!Number.isInteger(maxSettlements)||maxSettlements<1||maxSettlements>25)throw Error('Invalid settlement budget');
 const heartbeat=await rpc('ace_doubles_worker_heartbeat_candidate_v1',{});
 if(typeof heartbeat?.paused!=='boolean'||typeof heartbeat?.admission_enabled!=='boolean')throw Error('Invalid heartbeat');
 if(heartbeat.paused||stop())return {status:'paused',stored:0,settled:0,quarantined:0,errors:0};
 const watch=await rpc('ace_doubles_watchdog_candidate_v1',{});
 if(!Number.isInteger(watch?.quarantined_total)||watch.quarantined_total<0||!Number.isInteger(watch?.quarantined_now)||watch.quarantined_now<0||watch.quarantined_now>watch.quarantined_total)throw Error('Invalid watchdog response');
 const due=await rpc('ace_doubles_due_settlement_candidate_v1',{});
 if(!Array.isArray(due)||due.length>25||new Set(due).size!==due.length||due.some(x=>typeof x!=='string'||!uuid.test(x)))throw Error('Invalid due settlement list');
 const out={status:'ok',stored:0,settled:0,quarantined:watch.quarantined_total,errors:0};
 // Always give new reserved work a chance even if a settlement fails.
 // A disabled admission flag does not prevent draining already-owned matches.
 if(!stop()){
  try{const r=await tickVersionedDoubles(rpc);if(r?.status==='stored')out.stored++;else if(r?.status!=='idle')throw Error('Unexpected claim result');}catch{out.errors++;}
 }
 for(const match of due.slice(0,maxSettlements)){
  if(stop())break;
  // Refresh and respect an operator pause between bounded RPC operations.
  const h=await rpc('ace_doubles_worker_heartbeat_candidate_v1',{});
  if(typeof h?.paused!=='boolean')throw Error('Invalid heartbeat');
  if(h.paused)break;
  try{const r=await rpc('ace_doubles_finish_candidate_v1',{p_match_id:match});if(r?.status==='completed')out.settled++;else if(r?.status!=='already_settled')throw Error('Unexpected settlement result');}catch{out.errors++;}
 }
 return out;
}
async function main(){
 if(process.argv[2]!=='run')throw Error('Use run under a supervised server process');
 const rpc=connect();let stopped=false,failures=0;
 process.on('SIGINT',()=>{stopped=true;});process.on('SIGTERM',()=>{stopped=true;});
 while(!stopped){
  try{
   const r=await cycle(rpc,{stop:()=>stopped});
   if(r.stored||r.settled||r.errors||r.quarantined)console.log(JSON.stringify(r));
   failures=r.errors?failures+1:0;
  }catch{failures++;console.error('Doubles worker cycle failed');}
  if(failures>=5)throw Error('Repeated doubles worker failure; supervisor intervention required');
  if(!stopped)await delay(failures?5000:1000);
 }
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)main().catch(e=>{console.error(e.message);process.exitCode=1;});

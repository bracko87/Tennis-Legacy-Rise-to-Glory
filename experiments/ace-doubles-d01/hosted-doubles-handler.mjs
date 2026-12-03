// Hosted candidate transport. No credentials in the bundle or in response/log output.
const reply=(status,body)=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
const allowed=new Set(['ace_doubles_worker_heartbeat_candidate_v1','ace_doubles_watchdog_candidate_v1','ace_doubles_due_settlement_candidate_v1','ace_doubles_finish_candidate_v1','ace_doubles_claim_versioned_candidate_v1','ace_doubles_commit_versioned_candidate_v1']);
export function createDoublesTicketHandler({env,advance,transport=fetch}){
 return async request=>{
  if(request.method!=='POST')return reply(405,{status:'method_not_allowed'});
  if(env('ACE_DOUBLES_EDGE_ENABLED')!=='yes')return reply(503,{status:'disabled'});
  const ticket=request.headers.get('x-ace-doubles-ticket')||'';
  if(!/^[0-9a-f]{64}$/.test(ticket))return reply(403,{status:'forbidden'});
  let base,key;
  try{
   base=new URL(env('SUPABASE_URL'));const expected=new URL(env('ACE_DOUBLES_EXPECTED_PROJECT_URL'));
   key=env('SUPABASE_SERVICE_ROLE_KEY');
   if(!key||base.origin!==expected.origin||base.protocol!=='https:'||base.username||base.password||base.pathname!=='/'||base.search||base.hash)throw Error('configuration');
  }catch{return reply(503,{status:'misconfigured'});}
  const call=async(name,args)=>{
   const r=await transport(new URL('/rest/v1/rpc/'+name,base),{method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(args),redirect:'error',signal:AbortSignal.timeout(10000)});
   if(!r.ok)throw Error('RPC failed');
   return r.json();
  };
  let authorized=false;
  try{
   authorized=(await call('ace_doubles_hosted_redeem_candidate_v1',{p_ticket:ticket}))?.authorized===true;
   if(!authorized)return reply(403,{status:'forbidden'});
   const start=Date.now();
   const out=await advance(async(name,args)=>{
    if(!allowed.has(name))throw Error('Disallowed RPC');
    return call(name,args);
   },{maxSettlements:1,stop:()=>Date.now()-start>=50000});
   return reply(out.errors?503:200,{status:out.errors?'retry':out.status,stored:out.stored,settled:out.settled,quarantined:out.quarantined});
  }catch{return reply(503,{status:'retry'});}
  finally{
   if(authorized){try{await call('ace_doubles_hosted_release_candidate_v1',{p_ticket:ticket});}catch{/* bounded lease expiry permits recovery */}}
  }
 };
}

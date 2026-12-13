// Provider-only endpoint. Never accept a browser's assertion of a successful vote.
// Arena-Top100 official POST contract: secret, voted, reset, userid (opaque token).
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const digest=async s=>new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(s)));
async function secretEqual(a,b){
 if(typeof a!=='string'||typeof b!=='string'||a.length>256||b.length>256)return false;
 const [x,y]=await Promise.all([digest(a),digest(b)]);
 let diff=0;for(let i=0;i<x.length;i++)diff|=x[i]^y[i];return diff===0;
}
export function makePostbackHandler({arenaSecret,record,now=Date.now}){
 const response=(status,body)=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
 return async function handle(req){
  // No secret-bearing GET URLs or third-party browser requests.
  if(req.method!=='POST')return response(405,{status:'method_not_allowed'});
  if(new URL(req.url).searchParams.get('provider')!=='arena_top100')return response(404,{status:'unsupported_provider'});
  if(!arenaSecret||arenaSecret==='TEST'||arenaSecret.length<16||arenaSecret.length>256)return response(503,{status:'unconfigured'});
  if(req.headers.get('origin'))return response(403,{status:'forbidden'});
  if(!(req.headers.get('content-type')||'').toLowerCase().startsWith('application/x-www-form-urlencoded'))return response(415,{status:'invalid_request'});
  try{
   const body=await req.text();if(body.length>4096)return response(413,{status:'invalid_request'});
   const f=new URLSearchParams(body);
   for(const k of ['secret','voted','userid','reset'])if(f.getAll(k).length!==1)return response(400,{status:'invalid_request'});
   const secret=f.get('secret');
   if(secret==='TEST'||!await secretEqual(secret,arenaSecret))return response(403,{status:'forbidden'});
   const voted=f.get('voted');
   if(voted==='0')return response(200,{status:'ignored'});
   if(voted!=='1'||!UUID.test(f.get('userid')||'')||!/^\d{10}$/.test(f.get('reset')||''))return response(400,{status:'invalid_request'});
   const next=Number(f.get('reset'))*1000,t=now();
   if(!Number.isSafeInteger(next)||next<t-300000||next>t+7*86400000)return response(400,{status:'invalid_request'});
   // Provider IP and all other fields are deliberately discarded.
   const result=await record({p_provider:'arena_top100',p_token:f.get('userid'),p_next_vote_at:new Date(next).toISOString(),p_external_event_id:null});
   if(!result||typeof result.status!=='string')throw Error('Unavailable');
   if(['verified','duplicate','duplicate_event','cooldown'].includes(result.status))return response(200,{status:result.status});
   if(['disabled','provider_disabled'].includes(result.status))return response(503,{status:'disabled'});
   if(['expired','ineligible','invalid_intent','invalid_receipt'].includes(result.status))return response(200,{status:'ignored'});
   return response(503,{status:'unavailable'});
  }catch{return response(503,{status:'unavailable'})}
 }
}

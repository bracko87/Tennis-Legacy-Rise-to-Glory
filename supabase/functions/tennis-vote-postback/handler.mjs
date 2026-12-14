// Provider-only endpoint. Never accept a browser's assertion of a successful vote.
// Arena-Top100 official POST contract: secret, voted, reset, userid (opaque token).
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const digest=async s=>new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(s)));
async function secretEqual(a,b){
 if(typeof a!=='string'||typeof b!=='string'||a.length>256||b.length>256)return false;
 const [x,y]=await Promise.all([digest(a),digest(b)]);
 let diff=0;for(let i=0;i<x.length;i++)diff|=x[i]^y[i];return diff===0;
}
// Web Game Charts signed POST contract (https://webgamecharts.com/developers).
// Sign the exact raw bytes; verify before parsing or granting any receipt.
async function signedVote(req,{secret,listing,now,record,response,provider='webgamecharts'}){
 if(!secret||secret.length<16||secret.length>256||!listing)return response(503,{status:'unconfigured'});
 if(!(req.headers.get('content-type')||'').toLowerCase().startsWith('application/json'))return response(415,{status:'invalid_request'});
 const ts=req.headers.get('x-toplist-timestamp')||'',sig=req.headers.get('x-toplist-signature')||'';
 if(!/^\d{10}$/.test(ts)||!/^sha256=[a-f0-9]{64}$/.test(sig)||Math.abs(now()-Number(ts)*1000)>300000)return response(401,{status:'forbidden'});
 if(req.headers.get('x-toplist-event')!=='vote')return response(400,{status:'invalid_request'});
 const bytes=new Uint8Array(await req.arrayBuffer());
 if(bytes.length>4096)return response(413,{status:'invalid_request'});
 const prefix=new TextEncoder().encode(ts+'.'),message=new Uint8Array(prefix.length+bytes.length);
 message.set(prefix);message.set(bytes,prefix.length);
 const key=await crypto.subtle.importKey('raw',new TextEncoder().encode(secret),{name:'HMAC',hash:'SHA-256'},false,['verify']);
 const signature=Uint8Array.from(sig.slice(7).match(/../g),hex=>parseInt(hex,16));
 if(!await crypto.subtle.verify('HMAC',key,signature,message))return response(401,{status:'forbidden'});
 let v;try{v=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes));}catch{return response(400,{status:'invalid_request'})}
 if(!v||typeof v!=='object'||Array.isArray(v)||v.event!=='vote'||v.site!==(provider==='browsergameradar'?'browsergameradar.com':'webgamecharts.com')||v.listing!==listing||typeof v.test!=='boolean')return response(400,{status:'invalid_request'});
 // Signed dashboard tests and votes without an incentive token never earn anything.
 if(v.test||v.incentive===null)return response(200,{status:'ignored'});
 if(typeof v.incentive!=='string'||!UUID.test(v.incentive)||typeof v.vote_id!=='string'||!/^[A-Za-z0-9_.:-]{1,128}$/.test(v.vote_id))return response(400,{status:'invalid_request'});
 const voted=v.voted_at*1000,t=now();
 // Radar resets daily at midnight UTC, not 24 hours after the last vote.
 const radar=provider==='browsergameradar';
 const next=radar?(Math.floor(voted/86400000)+1)*86400000:v.next_vote_at*1000;
 if(!Number.isSafeInteger(v.voted_at)||(!radar&&!Number.isSafeInteger(v.next_vote_at))||voted>t+300000||voted<t-1800000||next<voted||next<t-300000||next>t+7*86400000)return response(400,{status:'invalid_request'});
 if(radar&&!UUID.test(v.vote_id))return response(400,{status:'invalid_request'});
 if(radar&&Math.floor(voted/86400000)!==Math.floor(t/86400000))return response(200,{status:'ignored'});
 return receiptResponse(await record({p_provider:provider,p_token:v.incentive,p_next_vote_at:new Date(next).toISOString(),p_external_event_id:v.vote_id}),response);
}
function receiptResponse(result,response){
 if(!result||typeof result.status!=='string')throw Error('Unavailable');
 if(['verified','duplicate','duplicate_event','cooldown'].includes(result.status))return response(200,{status:result.status});
 if(['disabled','provider_disabled'].includes(result.status))return response(503,{status:'disabled'});
 if(['expired','ineligible','invalid_intent','invalid_receipt'].includes(result.status))return response(200,{status:'ignored'});
 return response(503,{status:'unavailable'});
}
export function makePostbackHandler({arenaSecret,chartsSecret,chartsListing,radarSecret,record,now=Date.now}){
 const response=(status,body)=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
 return async function handle(req){
  // No secret-bearing GET URLs or third-party browser requests.
  if(req.method!=='POST')return response(405,{status:'method_not_allowed'});
  const provider=new URL(req.url).searchParams.get('provider');
  if(req.headers.get('origin'))return response(403,{status:'forbidden'});
  if(provider==='browsergameradar'){
   if(!/^[a-f0-9]{64}$/.test(radarSecret??''))return response(503,{status:'unconfigured'});
   try{return await signedVote(req,{secret:radarSecret,listing:'tennis-legacy-rise-to-glory',now,record,response,provider});}
   catch{return response(503,{status:'unavailable'})}
  }
  if(provider==='webgamecharts'){
   try{return await signedVote(req,{secret:chartsSecret,listing:chartsListing,now,record,response});}
   catch{return response(503,{status:'unavailable'})}
  }
  if(provider!=='arena_top100')return response(404,{status:'unsupported_provider'});
  if(!arenaSecret||arenaSecret==='TEST'||arenaSecret.length<16||arenaSecret.length>256)return response(503,{status:'unconfigured'});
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
   return receiptResponse(result,response);
  }catch{return response(503,{status:'unavailable'})}
 }
}

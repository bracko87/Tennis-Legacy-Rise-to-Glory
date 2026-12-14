// Dependency-injected request handler. No client-supplied actor or user ID.
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const providers=new Set(['vote4us','webgamejp','browsergamestop','browsermmorpg','arena_top100','browsergameradar','onlinesportmanagers'])
const allowedOrigins=new Set(['https://tennislegacygame.com','https://www.tennislegacygame.com'])
export function makeHandler({authenticate,call,adminLookup,readAdmin,allowLocal=false}){
 return async function handle(req){
  const origin=req.headers.get('origin')
  const allowed=!origin||allowedOrigins.has(origin)||(allowLocal&&/^http:\/\/(localhost|127\.0\.0\.1):\d+$/.test(origin))
  const headers={'Content-Type':'application/json','Cache-Control':'no-store','Vary':'Origin','Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info','Access-Control-Allow-Methods':'POST, OPTIONS',...(origin&&allowed?{'Access-Control-Allow-Origin':origin}:{})}
  const reply=(status,body)=>new Response(JSON.stringify(body),{status,headers})
  if(!allowed)return reply(403,{status:'forbidden'})
  if(req.method==='OPTIONS')return reply(200,{})
  if(req.method!=='POST')return reply(405,{status:'invalid_request'})
  const token=req.headers.get('authorization')?.match(/^Bearer\s+([^\s]+)$/i)?.[1]
  if(!token)return reply(401,{status:'unauthenticated'})
  try{
   const user=await authenticate(token)
   if(!user?.id||!UUID.test(user.id))return reply(401,{status:'unauthenticated'})
   if(user.is_anonymous||!user.email_confirmed_at)return reply(403,{status:'ineligible'})
   let body
   try{const raw=await req.text();if(raw.length>4096)return reply(413,{status:'invalid_request'});body=JSON.parse(raw)}catch{return reply(400,{status:'invalid_request'})}
   if(!body||typeof body!=='object'||Array.isArray(body))return reply(400,{status:'invalid_request'})
   const action=body.action
   if(action==='admin_status'||action==='admin_suspend'){
    if(!await adminLookup(user.id))return reply(403,{status:'forbidden'})
    if(typeof body.target!=='string'||!UUID.test(body.target))return reply(400,{status:'invalid_request'})
    if(action==='admin_status')return reply(200,{status:'ok',account:await readAdmin(body.target)})
    if(typeof body.suspended!=='boolean'||typeof body.reason!=='string'||body.reason.trim().length<3||body.reason.trim().length>1000)return reply(400,{status:'invalid_request'})
    const changed=await call('tennis_vote_set_suspension_v1',{p_actor:user.id,p_user:body.target,p_suspended:body.suspended,p_reason:body.reason.trim()})
    return reply(200,{status:'ok',changed})
   }
   if(!['status','enroll','start','claim','reward_ack'].includes(action))return reply(400,{status:'invalid_request'})
   if((action==='start'||action==='claim')&&!providers.has(body.provider))return reply(400,{status:'invalid_request'})
   if(action==='claim'&&(typeof body.token!=='string'||!UUID.test(body.token)||body.confirmed!==true))return reply(400,{status:'invalid_request'})
   if(action==='reward_ack'&&(typeof body.token!=='string'||!UUID.test(body.token)))return reply(400,{status:'invalid_request'})
   if(action==='enroll'&&body.confirmed!==true)return reply(400,{status:'invalid_request'})
   const result=await call('tennis_vote_action_v1',{p_user:user.id,p_action:action,p_provider:action==='start'||action==='claim'?body.provider:null,p_token:action==='claim'||action==='reward_ack'?body.token:null,p_confirmed:body.confirmed===true})
   return reply(200,result)
  }catch{return reply(503,{status:'unavailable'})}
 }
}

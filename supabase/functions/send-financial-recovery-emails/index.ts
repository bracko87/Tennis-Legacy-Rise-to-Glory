import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const RELAY_URL="https://okuravitxocyevkexfgi.supabase.co/functions/v1/tennis-legacy-email-relay";
const json=(body:Record<string,unknown>,status=200)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
async function equalToken(a:string,b:string){
 const encode=new TextEncoder();
 const [x,y]=await Promise.all([crypto.subtle.digest("SHA-256",encode.encode(a)),crypto.subtle.digest("SHA-256",encode.encode(b))]);
 const aa=new Uint8Array(x),bb=new Uint8Array(y);let diff=0;for(let i=0;i<aa.length;i++)diff|=aa[i]^bb[i];return diff===0;
}
type Job={job_id:string;lease_id:string;recipient_email:string;subject:string;text_body:string;attempt_no:number};
Deno.serve(async req=>{
 if(req.method!=="POST")return json({error:"method_not_allowed"},405);
 const cron=Deno.env.get("FINANCIAL_RECOVERY_EMAIL_CRON_TOKEN");
 const relay=Deno.env.get("TENNIS_LEGACY_EMAIL_RELAY_TOKEN");
 const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!cron||!relay||!url||!key)return json({error:"configuration_missing"},503);
 if(!await equalToken(req.headers.get("x-financial-recovery-cron-token")??"",cron))return json({error:"unauthorized"},401);
 const admin=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
 const {data,error}=await admin.rpc("claim_tennis_recovery_emails_v1",{p_limit:10});
 if(error)return json({error:"claim_failed"},500);
 const jobs=(data??[]) as Job[];let sent=0,failed=0,unconfirmed=0;
 for(const job of jobs){
   let ok=false,provider:string|null=null,code="network_error";
   try{
     const res=await fetch(RELAY_URL,{method:"POST",headers:{"Content-Type":"application/json","x-tennis-legacy-relay-token":relay},body:JSON.stringify({to:[job.recipient_email],subject:job.subject,text:job.text_body,idempotencyKey:"tennis-financial-recovery-"+job.job_id}),signal:AbortSignal.timeout(15000)});
     const payload=await res.json().catch(()=>null);
     ok=res.ok&&payload?.ok===true&&typeof payload.id==="string";
     if(ok)provider=payload.id;else code="relay_http_"+res.status;
   }catch{/* Retry using same idempotency key. Never log email or credentials. */}
   const result=await admin.rpc("finish_tennis_recovery_email_v1",{p_job_id:job.job_id,p_lease_id:job.lease_id,p_sent:ok,p_provider_id:provider,p_error_code:ok?null:code});
   if(result.error||result.data!==true)unconfirmed++;else if(ok)sent++;else failed++;
 }
 return json({status:failed||unconfirmed?"partial":"processed",claimed:jobs.length,sent,failed,unconfirmed},failed||unconfirmed?503:200);
});

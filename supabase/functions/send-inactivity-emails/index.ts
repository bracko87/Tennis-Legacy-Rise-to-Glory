import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const relay = "https://okuravitxocyevkexfgi.supabase.co/functions/v1/tennis-legacy-email-relay";
const reply = (data: unknown, status=200) => Response.json(data,{status});
Deno.serve(async req => {
 if(req.method!=="POST") return reply({error:"Method not allowed"},405);
 if(Deno.env.get("INACTIVITY_EMAIL_ENABLED")!=="true") return reply({status:"disabled"},503);
 const body=await req.json().catch(()=>({}));
 const token=typeof body.cron_token==="string"?body.cron_token:"";
 const admin=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false,autoRefreshToken:false}});
 const auth=await admin.rpc("validate_system_alert_cron_token_v1",{p_token:token});
 if(auth.error||auth.data!==true) return reply({error:"Unauthorized"},401);
 const claimed=await admin.rpc("claim_tennis_inactivity_emails_v1");
 if(claimed.error) return reply({error:"Claim failed"},500);
 let sent=0,failed=0,skipped=0;
 for(const job of claimed.data??[]){
  const current=await admin.rpc("get_tennis_inactivity_email_v1",{p_id:job.job_id,p_token:job.token});
  const a=current.data?.[0];
  if(current.error||!a||!a.email){skipped++;continue;}
  const subjects:Record<number,string>={15:"We miss you at Tennis Legacy!",30:"Your tennis career is waiting for you",45:"Important: Your Tennis Legacy account is inactive",55:"Final warning: Your Tennis Legacy account is inactive"};
  const subject=subjects[a.threshold_days];
  if(!subject){skipped++;continue;}
  const text="Hello!\n\nYour Tennis Legacy account has been inactive for "+a.inactivity_days+" days. Our inactivity policy provides for account deletion after 60 days, subject to safety checks. Please sign in to keep your account active.\n\nTennis Legacy Team";
  let accepted=false;
  try {
   const result=await fetch(relay,{method:"POST",headers:{"Content-Type":"application/json","x-tennis-legacy-relay-token":token},body:JSON.stringify({to:[a.email],subject,text,html:"<p>"+text.replaceAll("\n","<br>")+"</p>",idempotencyKey:"tennis-inactivity-"+job.job_id}),signal:AbortSignal.timeout(20000)});
   accepted=result.ok;
  }catch{accepted=false;}
  const finish=await admin.rpc("finish_tennis_inactivity_email_v1",{p_id:job.job_id,p_token:job.token,p_sent:accepted});
  if(accepted&&!finish.error&&finish.data===true)sent++;else failed++;
 }
 return reply({sent,failed,skipped});
});

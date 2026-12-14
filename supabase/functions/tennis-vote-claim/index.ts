import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { makeHandler } from "./handler.mjs";
const url=Deno.env.get("SUPABASE_URL");
const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if(!url||!key)throw new Error("Missing backend configuration");
const admin=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
Deno.serve(makeHandler({
 authenticate:async(token:string)=>{const {data,error}=await admin.auth.getUser(token);return error?null:data.user},
 call:async(name:string,args:Record<string,unknown>)=>{const {data,error}=await admin.rpc(name,args);if(error)throw error;return data},
 adminLookup:async(id:string)=>{const {data,error}=await admin.from("app_admins").select("user_id").eq("user_id",id).eq("role","admin").eq("is_active",true).maybeSingle();if(error)throw error;return !!data},
 readAdmin:async(id:string)=>{const {data,error}=await admin.from("tennis_vote_accounts_v1").select("user_id,enrolled_at,suspended,cycle,streak,pending_coins,monthly_paid,last_completed").eq("user_id",id).maybeSingle();if(error)throw error;return data},
 allowLocal:Deno.env.get("TENNIS_VOTE_ALLOW_LOCAL")==="true"
}));

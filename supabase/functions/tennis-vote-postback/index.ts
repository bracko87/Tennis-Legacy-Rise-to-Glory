import {createClient} from "npm:@supabase/supabase-js@2.49.4";
import {makePostbackHandler} from "./handler.mjs";
const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if(!url||!key)throw Error("Missing backend configuration");
const backend=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
Deno.serve(makePostbackHandler({
 arenaSecret:Deno.env.get("TENNIS_VOTE_ARENA_SECRET"),
 radarSecret:Deno.env.get("TENNIS_VOTE_RADAR_SECRET"),
 chartsSecret:Deno.env.get("TENNIS_VOTE_CHARTS_SECRET"),
 chartsListing:Deno.env.get("TENNIS_VOTE_CHARTS_LISTING"),
 record:async(args:Record<string,unknown>)=>{const {data,error}=await backend.rpc("tennis_vote_record_verified_v1",args);if(error)throw error;return data}
}));

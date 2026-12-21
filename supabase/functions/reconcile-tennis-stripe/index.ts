import { verifyPayment } from "./verify-payment.mjs";
import { createClient } from "npm:@supabase/supabase-js@2.49.4";

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Method not allowed", {status:405});
  const role = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("STRIPE_SECRET_KEY");
  if (!role || !url || !key) return new Response("Configuration unavailable",{status:503});
  if (req.headers.get("Authorization") !== "Bearer " + role)
    return new Response("Forbidden",{status:403});
  const db = createClient(url,role,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data: rows,error} = await db.from("tennis_stripe_subscription_history")
    .select("stripe_subscription_id,stripe_customer_id,user_id,updated_at")
    .eq("reconciliation_required",true).order("updated_at").limit(20);
  if(error) return new Response("Queue unavailable",{status:503});
  const results = [];
  const objectId = (v: any) => typeof v === "string" ? v : v?.id;
  for(const row of rows ?? []) {
    try {
      const endpoint = "https://api.stripe.com/v1/subscriptions/" +
        encodeURIComponent(row.stripe_subscription_id) + "?expand[]=latest_invoice";
      const response = await fetch(endpoint,{headers:{
        Authorization:"Bearer "+key,"Stripe-Version":"2024-06-20"
      },signal:AbortSignal.timeout(10000)});
      if(!response.ok) throw new Error("stripe_unavailable");
      const sub = await response.json();
      if(sub.id !== row.stripe_subscription_id ||
         objectId(sub.customer) !== row.stripe_customer_id)
        throw new Error("ownership_mismatch");
      const invoice = sub.latest_invoice;
      let verified = false;
      if(invoice && typeof invoice === "object" && invoice.status === "paid" &&
         invoice.currency === "eur" && Number.isSafeInteger(invoice.amount_paid) &&
         invoice.amount_paid > 0 && objectId(invoice.subscription) === sub.id &&
         objectId(invoice.customer) === row.stripe_customer_id) {
        const {data: bill,error: billError} = await db.from("billing_transactions")
          .select("id,status,kind,amount_eur_cents,stripe_invoice_id,user_id,stripe_subscription_id,stripe_customer_id")
          .eq("stripe_invoice_id",invoice.id).eq("user_id",row.user_id)
          .eq("stripe_subscription_id",sub.id)
          .eq("stripe_customer_id",row.stripe_customer_id).maybeSingle();
        if(billError) throw new Error("billing_lookup_failed");
        verified = verifyPayment(row, sub, invoice, bill);
      }
      results.push({subscription:sub.id,status:sub.status,
        matchingBillingRecord:verified,mode:"preview_only"});
    } catch {
      results.push({subscription:row.stripe_subscription_id,status:"unresolved"});
    }
  }
  return Response.json({mode:"preview_only",examined:results.length,results});
});

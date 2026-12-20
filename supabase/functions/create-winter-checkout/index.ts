import { createClient } from "npm:@supabase/supabase-js@2"
import Stripe from "npm:stripe@22"

Deno.serve(async (req) => {
  const headers = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Content-Type": "application/json",
  }
  const reply = (data: unknown, status = 200) => new Response(JSON.stringify(data), { status, headers })
  if (req.method === "OPTIONS") return new Response(null, { headers })
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405)
  try {
    const auth = req.headers.get("Authorization")
    if (!auth?.startsWith("Bearer ")) return reply({ error: "Authentication required" }, 401)
    const env = (key: string) => {
      const value = Deno.env.get(key)
      if (!value) throw new Error("Missing server configuration")
      return value
    }
    const client = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
      global: { headers: { Authorization: auth } },
      auth: { persistSession: false },
    })
    const { data: { user }, error: authError } = await client.auth.getUser(auth.slice(7))
    if (authError || !user || user.is_anonymous !== false) return reply({ error: "Permanent account required" }, 403)
    const { catalog_code } = await req.json()
    const percentages: Record<string, number> = { premium_quarterly: 20, premium_half_yearly: 25, premium_yearly: 30 }
    if (typeof catalog_code !== "string" || !Object.hasOwn(percentages, catalog_code)) return reply({ error: "Unsupported offer" }, 400)
    const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } })
    const now = new Date().toISOString()
    const { data: campaign, error: campaignError } = await admin.from("studio_promotional_campaigns")
      .select("campaign_key,ends_at").eq("campaign_key", "winter-nations-2026")
      .eq("enabled", true).lte("starts_at", now).gt("ends_at", now).maybeSingle()
    if (campaignError) throw campaignError
    if (!campaign) return reply({ status: "inactive" })
    const { data: offer, error: offerError } = await admin.from("studio_campaign_payment_offers")
      .select("stripe_coupon_id,discount_percent,first_payment_only").eq("campaign_key", campaign.campaign_key)
      .eq("offer_code", catalog_code).eq("enabled", true).maybeSingle()
    const pct = percentages[catalog_code]
    if (offerError || !offer || !offer.first_payment_only || offer.discount_percent !== pct ||
        offer.stripe_coupon_id !== `winter_nations_2026_premium_${pct}`) return reply({ error: "Offer unavailable" }, 503)
    const { data: item, error: itemError } = await admin.from("commerce_catalog_items")
      .select("code,kind,coins,price_eur_cents,stripe_price_id,stripe_product_id")
      .eq("code", catalog_code).eq("is_active", true).eq("kind", "premium").single()
    if (itemError || !item) return reply({ error: "Package unavailable" }, 503)
    const stripe = new Stripe(env("STRIPE_SECRET_KEY"))
    const [price, coupon] = await Promise.all([stripe.prices.retrieve(item.stripe_price_id), stripe.coupons.retrieve(offer.stripe_coupon_id)])
    const months = catalog_code === "premium_quarterly" ? 3 : catalog_code === "premium_half_yearly" ? 6 : 12
    const intervalMonths = price.recurring?.interval === "year" ? 12 * price.recurring.interval_count : price.recurring?.interval === "month" ? price.recurring.interval_count : 0
    if (!price.active || price.currency !== "eur" || price.unit_amount !== item.price_eur_cents ||
        intervalMonths !== months || (typeof price.product === "string" ? price.product : price.product.id) !== item.stripe_product_id ||
        !coupon.valid || coupon.duration !== "once" || coupon.percent_off !== pct) return reply({ error: "Offer configuration mismatch" }, 503)
    const end = Math.floor(Date.parse(campaign.ends_at) / 1000)
    if (end - Math.floor(Date.now() / 1000) < 1860) return reply({ error: "Promotional checkout is closing" }, 409)
    // Keep this endpoint fail-closed until intent snapshots and webhook validation are installed.
    return reply({ error: "Promotional payment fulfillment is not enabled yet" }, 503)
  } catch (error) {
    console.error("Winter checkout:", error)
    return reply({ error: "Promotional checkout unavailable" }, 503)
  }
})

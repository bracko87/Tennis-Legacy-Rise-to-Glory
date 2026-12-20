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
    if (typeof catalog_code !== "string" || !catalog_code) return reply({ error: "Unsupported offer" }, 400)
    const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } })
    const now = new Date().toISOString()
    const { data: campaign, error: campaignError } = await admin.from("studio_promotional_campaigns")
      .select("campaign_key,ends_at").eq("campaign_key", "winter-nations-2026")
      .eq("enabled", true).lte("starts_at", now).gt("ends_at", now).maybeSingle()
    if (campaignError) throw campaignError
    if (!campaign) return reply({ status: "inactive" })
    const isCoin = !Object.hasOwn(percentages, catalog_code)
    if (isCoin) {
      const { data: item, error: itemError } = await admin.from("commerce_catalog_items")
        .select("code,kind,coins,price_eur_cents,stripe_price_id,stripe_product_id")
        .eq("code", catalog_code).eq("is_active", true).eq("kind", "coin_pack").single()
      const { data: offer, error: offerError } = await admin.from("studio_campaign_payment_offers")
        .select("discount_percent").eq("campaign_key", campaign.campaign_key)
        .eq("offer_code", "coin_packs").eq("enabled", true).single()
      if (itemError || !item || offerError || offer?.discount_percent !== 20 ||
          Deno.env.get("WINTER_COIN_FULFILLMENT_READY") !== "true")
        return reply({ error: "Coin offer unavailable" }, 503)
      const stripe = new Stripe(env("STRIPE_SECRET_KEY"))
      const price = await stripe.prices.retrieve(item.stripe_price_id)
      if (!price.active || price.type !== "one_time" || price.currency !== "eur" ||
          price.unit_amount !== item.price_eur_cents ||
          (typeof price.product === "string" ? price.product : price.product.id) !== item.stripe_product_id)
        return reply({ error: "Coin price mismatch" }, 503)
      const nowSeconds = Math.floor(Date.now() / 1000)
      const expires = Math.min(Math.floor(Date.parse(campaign.ends_at) / 1000), nowSeconds + 3600)
      if (expires - nowSeconds < 1860) return reply({ error: "Promotion checkout closing" }, 409)
      const amount = Math.round(item.price_eur_cents * 0.8)
      const { data: intent, error: intentError } = await client.rpc("create_commerce_checkout_intent_v1", { p_catalog_code: catalog_code })
      if (intentError || intent?.status !== "ready" || !intent.intent_id)
        return reply({ error: "Checkout authorization failed" }, 503)
      const { data: authorized, error: authorizationError } = await admin.from("commerce_checkout_intents")
        .update({ campaign_key: campaign.campaign_key, authorized_amount_cents: amount,
          authorized_regular_amount_cents: item.price_eur_cents, authorized_coupon_id: "server_coin_discount_20",
          authorized_price_id: price.id, authorized_at: new Date().toISOString(),
          expires_at: new Date(expires * 1000).toISOString() })
        .eq("id", intent.intent_id).eq("user_id", user.id).eq("catalog_code", catalog_code)
        .eq("status", "open").is("campaign_key", null).select("id").single()
      if (authorizationError || !authorized) return reply({ error: "Checkout authorization failed" }, 503)
      const session = await stripe.checkout.sessions.create({
        mode: "payment",
        line_items: [{ price_data: { currency: "eur", product: item.stripe_product_id, unit_amount: amount }, quantity: 1 }],
        client_reference_id: intent.intent_id, customer_email: user.email,
        metadata: { game: "tennis_legacy", kind: "coin_pack", coins: String(item.coins),
          catalog_code, campaign_key: campaign.campaign_key, campaign_coupon_id: "server_coin_discount_20",
          checkout_intent_id: intent.intent_id },
        expires_at: expires,
        success_url: "https://tennislegacygame.com/game/pro-packages?checkout=success&session_id={CHECKOUT_SESSION_ID}",
        cancel_url: "https://tennislegacygame.com/game/pro-packages",
      }, { idempotencyKey: "winter_tennis_coin_" + intent.intent_id })
      if (!session.url || session.amount_total !== amount || session.currency !== "eur") {
        if (session.status === "open") await stripe.checkout.sessions.expire(session.id)
        return reply({ error: "Promotional price verification failed" }, 503)
      }
      const { data: bound, error: bindError } = await admin.from("commerce_checkout_intents")
        .update({ stripe_checkout_session_id: session.id }).eq("id", intent.intent_id)
        .eq("status", "open").select("id").single()
      if (bindError || !bound) {
        if (session.status === "open") await stripe.checkout.sessions.expire(session.id)
        return reply({ error: "Checkout session authorization failed" }, 503)
      }
      return reply({ status: "ready", url: session.url })
    }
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
    // Do not create sessions until the database fulfillment migration is verified.
    if (Deno.env.get("WINTER_PAYMENT_FULFILLMENT_READY") !== "true") {
      return reply({ error: "Promotional payment fulfillment is not enabled yet" }, 503)
    }
    const { data: intent, error: intentError } = await client.rpc("create_commerce_checkout_intent_v1", { p_catalog_code: catalog_code })
    if (intentError || !intent) return reply({ error: "Checkout authorization failed" }, 503)
    if (intent.status === "already_premium") return reply(intent)
    if (intent.status !== "ready" || !intent.intent_id) return reply({ error: "Checkout authorization failed" }, 503)
    const expires = Math.min(end, Math.floor(Date.now() / 1000) + 3600)
    const amount = Math.round(item.price_eur_cents * (100 - pct) / 100)
    const { data: authorized, error: authorizationError } = await admin.from("commerce_checkout_intents")
      .update({
        campaign_key: campaign.campaign_key,
        authorized_amount_cents: amount,
        authorized_regular_amount_cents: item.price_eur_cents,
        authorized_coupon_id: coupon.id,
        authorized_price_id: price.id,
        authorized_at: new Date().toISOString(),
        expires_at: new Date(expires * 1000).toISOString(),
      })
      .eq("id", intent.intent_id).eq("user_id", user.id).eq("catalog_code", catalog_code)
      .eq("status", "open").is("campaign_key", null).select("id").single()
    if (authorizationError || !authorized) return reply({ error: "Checkout authorization failed" }, 503)
    const metadata = {
      game: "tennis_legacy", kind: "premium", plan_code: catalog_code,
      billing_months: String(months), coins: String(item.coins),
      campaign_key: campaign.campaign_key, campaign_coupon_id: coupon.id,
      checkout_intent_id: intent.intent_id,
    }
    const session = await stripe.checkout.sessions.create({
      mode: "subscription",
      line_items: [{ price: price.id, quantity: 1 }],
      discounts: [{ coupon: coupon.id }],
      client_reference_id: intent.intent_id,
      customer_email: user.email,
      metadata,
      subscription_data: { metadata },
      expires_at: expires,
      success_url: "https://tennislegacygame.com/game/pro-packages?checkout=success&session_id={CHECKOUT_SESSION_ID}",
      cancel_url: "https://tennislegacygame.com/game/pro-packages",
    }, { idempotencyKey: "winter_tennis_" + intent.intent_id })
    if (!session.url || session.amount_total !== amount || session.currency !== "eur") {
      await stripe.checkout.sessions.expire(session.id)
      return reply({ error: "Promotional price verification failed" }, 503)
    }
    const { data: bound, error: bindError } = await admin.from("commerce_checkout_intents")
      .update({ stripe_checkout_session_id: session.id })
      .eq("id", intent.intent_id).eq("status", "open").select("id").single()
    if (bindError || !bound) {
      await stripe.checkout.sessions.expire(session.id)
      return reply({ error: "Checkout session authorization failed" }, 503)
    }
    return reply({ status: "ready", url: session.url })
  } catch (error) {
    console.error("Winter checkout:", error)
    return reply({ error: "Promotional checkout unavailable" }, 503)
  }
})

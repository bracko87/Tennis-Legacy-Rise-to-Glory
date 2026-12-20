import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
const source=readFileSync(new URL('../supabase/functions/create-winter-checkout/index.ts',import.meta.url),'utf8').replace(/^import .*$/gm,'');
function fixture(overrides={}) {
 const calls=[];
 const code=overrides.code??'premium_half_yearly';
 const coin=code==='coins_270';
 const item={code,kind:coin?'coin_pack':'premium',coins:coin?270:180,price_eur_cents:coin?999:1849,stripe_price_id:'price_test',stripe_product_id:'prod_test'};
 const campaign={campaign_key:'winter-nations-2026',ends_at:new Date(Date.now()+7200000).toISOString()};
 const offer={discount_percent:coin?20:25,first_payment_only:true,stripe_coupon_id:'winter_nations_2026_premium_25'};
 const price={id:'price_test',active:true,type:coin?'one_time':'recurring',currency:'eur',unit_amount:item.price_eur_cents,product:'prod_test',recurring:{interval:'month',interval_count:6},...overrides.price};
 const coupon={id:offer.stripe_coupon_id,valid:true,duration:'once',percent_off:25,...overrides.coupon};
 const rows={studio_promotional_campaigns:overrides.inactive?null:campaign,studio_campaign_payment_offers:offer,commerce_catalog_items:item};
 const db={auth:{getUser:async()=>({data:{user:{id:'u1',is_anonymous:!!overrides.guest,email:'test@example.invalid'}}})},rpc:async()=>({data:{status:'ready',intent_id:'intent1'}}),from(table){
 let updating=false, payload;
 const chain={select(){return chain},eq(){return chain},lte(){return chain},gt(){return chain},is(){return chain},update(v){updating=true;payload=v;calls.push(['update',v]);return chain},async single(){return chain.maybeSingle()},async maybeSingle(){if(updating)return overrides.bindFailure&&payload.stripe_checkout_session_id?{error:'bind failed'}:{data:{id:'intent1'}};return {data:rows[table]}}};return chain;
 }};
 class Stripe {prices={retrieve:async()=>price};coupons={retrieve:async()=>coupon};checkout={sessions:{create:async(params)=>{calls.push(['create',params]);return {id:'cs_test',url:'https://checkout.stripe.com/test',status:'open',currency:'eur',amount_total:overrides.amount??(coin?799:1387)}},expire:async(id)=>{calls.push(['expire',id])}}}}
 let handler;
 const Deno={serve(fn){handler=fn},env:{get(k){return k.startsWith('WINTER_')?(overrides.notReady?'false':'true'):'mock'}}};
 new Function('Deno','createClient','Stripe',stripTypeScriptTypes(source))(Deno,()=>db,Stripe);
 return {calls,run:()=>handler(new Request('https://test.invalid',{method:'POST',headers:{Authorization:'Bearer mock'},body:JSON.stringify({catalog_code:code})}))};
}
test('valid six month checkout binds authorization before returning URL',async()=>{const f=fixture();assert.equal((await f.run()).status,200);assert.deepEqual(f.calls.map(x=>x[0]),['update','create','update']);assert.equal(f.calls[0][1].authorized_amount_cents,1387);assert.equal(f.calls[1][1].discounts[0].coupon,'winter_nations_2026_premium_25');});
test('valid coin checkout uses authorized discounted amount',async()=>{const f=fixture({code:'coins_270'});assert.equal((await f.run()).status,200);assert.equal(f.calls[1][1].line_items[0].price_data.unit_amount,799);});
for(const [name,opts,status] of [['inactive campaign',{inactive:true},200],['guest',{guest:true},403],['fulfillment disabled',{notReady:true},503],['wrong Stripe price',{price:{unit_amount:1}},503],['invalid coupon',{coupon:{valid:false}},503],['recurring discount',{coupon:{duration:'forever'}},503]])test(name,async()=>{const f=fixture(opts);const r=await f.run();assert.equal(r.status,status);assert.equal(f.calls.length,0);if(opts.inactive)assert.equal((await r.json()).status,'inactive');});
for(const [name,opts] of [['wrong Stripe total',{amount:1}],['session binding failure',{bindFailure:true}]])test(name,async()=>{const f=fixture(opts);assert.equal((await f.run()).status,503);assert.equal(f.calls.at(-1)[0],'expire');});

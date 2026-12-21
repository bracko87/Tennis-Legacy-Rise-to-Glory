import test from "node:test";
import assert from "node:assert/strict";
import {verifyPayment} from "../supabase/functions/reconcile-tennis-stripe/verify-payment.mjs";
const fixture=()=>[
 {stripe_subscription_id:"sub_test",stripe_customer_id:"cus_test",user_id:"user_test"},
 {id:"sub_test",customer:"cus_test",status:"active",latest_invoice:"in_test",current_period_start:100,current_period_end:300,items:{data:[{price:"price_test"}],has_more:false}},
 {id:"in_test",subscription:"sub_test",customer:"cus_test",status:"paid",currency:"eur",amount_paid:1387,lines:{data:[{subscription:"sub_test",price:"price_test",period:{start:100,end:300},proration:false}],has_more:false}},
 {status:"paid",kind:"premium_invoice",stripe_invoice_id:"in_test",user_id:"user_test",stripe_subscription_id:"sub_test",stripe_customer_id:"cus_test",amount_eur_cents:1387}
];
test("matching discounted paid invoice",()=>assert.equal(verifyPayment(...fixture(),200),true));
test("matching regular paid invoice",()=>{const f=fixture();f[2].amount_paid=f[3].amount_eur_cents=1849;assert.equal(verifyPayment(...f,200),true)});
for(const [name,mutate] of [
 ["wrong customer",f=>f[1].customer="other"],
 ["wrong user",f=>f[3].user_id="other"],
 ["unpaid",f=>f[2].status="open"],
 ["canceled",f=>f[1].status="canceled"],
 ["wrong amount",f=>f[3].amount_eur_cents=1],
 ["unfulfilled",f=>f[3].status="pending"],
 ["wrong period",f=>f[2].lines.data[0].period.end=400],
 ["wrong price",f=>f[2].lines.data[0].price="other"],
 ["proration",f=>f[2].lines.data[0].proration=true],
 ["wrong invoice",f=>f[1].latest_invoice="other"],
 ["wrong currency",f=>f[2].currency="usd"],
 ["missing billing record",f=>f[3]=null]
]) test(name,()=>{const f=fixture();mutate(f);assert.equal(verifyPayment(...f,200),false)});
test("expired period",()=>assert.equal(verifyPayment(...fixture(),300),false));

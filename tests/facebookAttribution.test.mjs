import test from 'node:test'
import assert from 'node:assert/strict'
import { facebookOrganicReferrer } from '../src/lib/facebookAttribution.mjs'
const campaign='?utm_source=facebook&utm_medium=social&utm_campaign=organic'
test('Facebook organic campaign uses a distinct existing session source bucket',()=>{
 assert.equal(facebookOrganicReferrer(campaign,null),'utm.facebook.social.organic')
 assert.equal(facebookOrganicReferrer(campaign,'l.facebook.com'),'utm.facebook.social.organic')
 assert.equal(facebookOrganicReferrer('', 'm.facebook.com'),'m.facebook.com')
 assert.equal(facebookOrganicReferrer('?utm_source=facebook&utm_medium=paid&utm_campaign=organic','example.com'),'example.com')
 assert.equal(facebookOrganicReferrer('?utm_source=facebook',null),null)
})

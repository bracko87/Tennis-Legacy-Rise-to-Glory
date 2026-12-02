import test from 'node:test'
import assert from 'node:assert/strict'
import { formatRealTimestamp, isValidTimeZone, resolveRealTimeZone, realTimeZoneOptions } from '../src/lib/realTimeZone.ts'
const time = (instant, zone) => formatRealTimestamp(instant, 'en-GB', zone, {hour:'2-digit',minute:'2-digit'})
test('Berlin winter and summer use correct offsets without labels',()=>{
 assert.equal(time('2026-12-02T12:30:00Z','Europe/Berlin'),'13:30')
 assert.equal(time('2027-07-02T12:30:00Z','Europe/Berlin'),'14:30')
 assert.equal(time('2026-12-02T12:30:00Z','America/New_York'),'07:30')
 assert.equal(time('2026-12-02T12:30:00Z','Asia/Tokyo'),'21:30')
})
test('date rollover uses the selected zone, never alters instant',()=>{
 const instant = new Date('2026-12-02T23:30:00Z')
 const before=instant.getTime()
 assert.equal(formatRealTimestamp(instant,'en-GB','Europe/Berlin',{day:'2-digit',month:'2-digit',year:'numeric'}),'03/12/2026')
 assert.equal(instant.getTime(),before)
})
test('automatic and invalid preferences are safe; Berlin is selectable',()=>{
 assert.equal(isValidTimeZone('Not/AZone'),false)
 assert.equal(isValidTimeZone('+01:00'),false)
 assert.equal(isValidTimeZone('auto'),true)
 assert.ok(isValidTimeZone(resolveRealTimeZone('auto')))
 assert.ok(realTimeZoneOptions('Europe/Berlin').includes('Europe/Berlin'))
 assert.equal(formatRealTimestamp('invalid','en-GB','Europe/Berlin'),'—')
})
test('even explicit zone names are omitted',()=>{
 assert.equal(formatRealTimestamp('2026-12-02T12:30:00Z','en-GB','Europe/Berlin',{hour:'2-digit',minute:'2-digit',timeZoneName:'short'}),'13:30')
})

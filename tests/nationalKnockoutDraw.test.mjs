import assert from 'node:assert/strict'
import test from 'node:test'
import { nationalKnockoutSeedOrder } from '../src/lib/nationalKnockoutDraw.mjs'

for (const capacity of [8, 16, 32]) {
  test(`national knockout ${capacity}: balanced stable slots`, () => {
    const order = nationalKnockoutSeedOrder(capacity)
    assert.equal(order.length, capacity)
    assert.deepEqual([...order].sort((a,b) => a-b), Array.from({length: capacity}, (_,i) => i+1))
    assert.equal(order[0], 1)
    assert.equal(order[capacity-1], 2)
    for (let count = 2; count <= capacity; count *= 2) {
      const blocks = order.flatMap((seed,index) => seed <= count ? [Math.floor(index / (capacity/count))] : [])
      assert.equal(new Set(blocks).size, count)
    }
    for (let i=0; i<capacity; i+=2) assert.equal(order[i]+order[i+1], capacity+1)
  })
}
test('invalid knockout capacity is rejected', () => {
  for (const capacity of [0,1,3,6,NaN]) assert.throws(() => nationalKnockoutSeedOrder(capacity), RangeError)
})

test('all incomplete 32-team draws require exactly entrants minus one played ties', () => {
  for (let count = 0; count <= 32; count++) {
    let row = nationalKnockoutSeedOrder(32).map(seed => seed <= count ? seed : null)
    let played = 0
    let finalists = null
    for (let round = 1; round <= 5; round++) {
      const next = []
      for (let i=0; i<row.length; i+=2) {
        const [left,right] = row.slice(i,i+2)
        if (left !== null && right !== null) {
          played++
          if (round === 5) finalists = [left,right]
        }
        next.push(left === null ? right : right === null ? left : Math.min(left,right))
      }
      row = next
    }
    assert.equal(played, Math.max(0,count-1))
    assert.equal(row[0], count ? 1 : null)
    if (count >= 2) assert.deepEqual(finalists.sort((a,b)=>a-b), [1,2])
  }
})

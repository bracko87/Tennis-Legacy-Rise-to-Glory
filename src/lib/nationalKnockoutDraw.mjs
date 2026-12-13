// Stable seeded knockout order. Earlier entrants remain in their assigned slots
// as later entrants fill the draw; the first two are in opposite halves.
export function nationalKnockoutSeedOrder(capacity) {
  if (!Number.isInteger(capacity) || capacity < 2 || !Number.isInteger(Math.log2(capacity))) {
    throw new RangeError('Knockout capacity must be a power of two')
  }
  let order = [1, 2]
  for (let size = 4; size <= capacity; size *= 2) {
    order = order.flatMap((seed, index) =>
      index % 2 === 0 ? [seed, size + 1 - seed] : [size + 1 - seed, seed],
    )
  }
  return order
}

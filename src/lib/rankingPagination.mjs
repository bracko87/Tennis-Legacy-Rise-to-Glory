// Keep the auto-positioning rules shared by the rankings screen and regression tests.
export const PAGE_SIZE = 50
const LOOKUP_SIZE = 100 // maximum accepted by the existing ranking RPCs

export function pageFromSearch(value) {
  if (typeof value !== 'string' || !/^\d+$/.test(value)) return null
  const page = Number(value)
  return Number.isSafeInteger(page) && page > 0 && (page - 1) * PAGE_SIZE <= 2147483647 ? page - 1 : null
}

export function pageForRank(value) {
  if (typeof value !== 'number' && typeof value !== 'string') return null
  const rank = Number(value)
  return Number.isSafeInteger(rank) && rank >= 1 ? Math.floor((rank - 1) / PAGE_SIZE) : null
}

// Singles uses the existing profile RPC (same ordering as the standings).
// Doubles has no standalone personal rank RPC, so use narrow, paginated
// reads of the existing doubles list instead of asking for a new backend API.
export async function resolveDefaultRankingPage({ playerId, discipline, fetchSinglesRank, fetchRows, signal }) {
  if (signal?.aborted || !playerId) return 0
  if (discipline === 'singles') {
    try {
      const page = pageForRank(await fetchSinglesRank())
      if (signal?.aborted) return 0
      if (page !== null) return page
    } catch (error) {
      if (signal?.aborted) return 0
      // Fall back to the authoritative ranking list if profile lookup fails.
    }
  }
  for (let offset = 0; !signal?.aborted; offset += LOOKUP_SIZE) {
    const rows = await fetchRows(offset, LOOKUP_SIZE)
    if (signal?.aborted) return 0
    const ownRow = rows.find(row => row.player_id === playerId)
    if (ownRow) return pageForRank(ownRow.rank_position) ?? 0
    if (rows.length < LOOKUP_SIZE) return 0
  }
  return 0
}

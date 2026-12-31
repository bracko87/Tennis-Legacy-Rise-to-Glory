import { createContext, useContext } from 'react'
import manifest from './candidates_v2.json'
import snapshot from './preview-data.json'
import { nativeCalendarRows } from './native-calendar-adapter.mjs'
import { seasonEvents } from './preview-model.mjs'

export { manifest, snapshot }
export type Selection = { season: 1 | 2; world: 'ATP' | 'WTA' }
export const SelectionContext = createContext<Selection>({ season: 1, world: 'ATP' })
export const useSelection = () => useContext(SelectionContext)
export const useAuth = () => ({ player: { world: useSelection().world } })
export function useGameClock() {
  const { season } = useSelection()
  return { season, loading: false, monthIndex: 6, month: 'July', day: 1, totalGameSeconds: ((season - 1) * 366 + 182) * 86400 }
}
export function usePremiumTournamentWatchlist() {
  return { watches: [], watchedIds: new Set(), isPremium: false, premiumLoading: false, loading: false, busyId: null, error: null, setWatch: denied }
}
function denied(): never { throw new Error('All write operations are disabled in this preview') }

export const supabase = Object.freeze({
  async rpc(name: string, args: Record<string, unknown>) {
    if (name !== 'get_tournament_calendar_v2') return denied()
    return { data: nativeCalendarRows(manifest, snapshot, args.p_season_number, args.p_world, args.p_calendar_month), error: null }
  },
})
export function findEvent(id: string, selection: Selection) {
  return seasonEvents(manifest, selection.season).find(t => id === ['preview', selection.world, selection.season, t.slug].join('-'))
}

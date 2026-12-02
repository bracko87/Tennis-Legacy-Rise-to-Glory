import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from 'react'
import { useAuth } from '../auth/AuthContext'
import { supabase } from '../lib/supabase'
import { AUTO_TIME_ZONE, isValidTimeZone } from '../lib/realTimeZone'

export type TableDensity = 'comfortable' | 'compact'
export type InterfacePreferences = { table_density: TableDensity; reduce_animations: boolean; time_zone: string }
export const DEFAULT_INTERFACE_PREFERENCES: Readonly<InterfacePreferences> = {
  table_density: 'comfortable',
  reduce_animations: false,
  time_zone: AUTO_TIME_ZONE,
}

type PreferencesContext = {
  preferences: InterfacePreferences
  loading: boolean
  saving: boolean
  timeZoneAvailable: boolean
  error: string | null
  save: (patch: Partial<InterfacePreferences>) => Promise<boolean>
}
const Context = createContext<PreferencesContext | null>(null)

export function GamePreferencesProvider({ children }: { children: ReactNode }) {
  const { user } = useAuth()
  const [preferences, setPreferences] = useState<InterfacePreferences>({ ...DEFAULT_INTERFACE_PREFERENCES })
  const [loading, setLoading] = useState(true)
  const [saving, setSaving] = useState(false)
  const [timeZoneAvailable, setTimeZoneAvailable] = useState(false)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false
    setLoading(true)
    setError(null)
    setPreferences({ ...DEFAULT_INTERFACE_PREFERENCES })
    setTimeZoneAvailable(false)
    if (!user?.id) {
      setLoading(false)
      return
    }
    void (async () => {
      const response = await supabase.from('user_interface_preferences_v1')
        .select('table_density,reduce_animations,time_zone').eq('user_id',user.id).maybeSingle()
      const missingColumn = response.error?.code === '42703' || response.error?.code === 'PGRST204'
      const legacy = missingColumn ? await supabase.from('user_interface_preferences_v1')
        .select('table_density,reduce_animations').eq('user_id',user.id).maybeSingle() : null
      if (cancelled) return
      const result = legacy ?? response
      if (result.error) setError(result.error.message)
      else {
        const data = result.data
        const zone = response.data?.time_zone
        setTimeZoneAvailable(!missingColumn)
        setPreferences({
          table_density: data?.table_density === 'compact' ? 'compact' : 'comfortable',
          reduce_animations: data?.reduce_animations === true,
          time_zone: isValidTimeZone(zone) ? zone : AUTO_TIME_ZONE,
        })
      }
      setLoading(false)
    })()
    return () => { cancelled = true }
  }, [user?.id])

  useEffect(() => {
    document.documentElement.dataset.tlgDensity = preferences.table_density
    document.documentElement.dataset.tlgReducedMotion = String(preferences.reduce_animations)
    return () => {
      delete document.documentElement.dataset.tlgDensity
      delete document.documentElement.dataset.tlgReducedMotion
    }
  }, [preferences.table_density, preferences.reduce_animations])

  const save = useCallback(async (patch: Partial<InterfacePreferences>) => {
    if (!user?.id || saving || loading) return false
    const next = { ...preferences, ...patch }
    if (next.table_density !== 'comfortable' && next.table_density !== 'compact') return false
    if (!isValidTimeZone(next.time_zone) || (patch.time_zone !== undefined && !timeZoneAvailable)) return false
    setSaving(true)
    setError(null)
    setPreferences(next)
    const { error: writeError } = await supabase.from('user_interface_preferences_v1')
      .upsert({ user_id:user.id, table_density:next.table_density, reduce_animations:next.reduce_animations, ...(timeZoneAvailable ? { time_zone:next.time_zone } : {}), updated_at:new Date().toISOString() },{onConflict:'user_id'})
    if (writeError) {
      setPreferences(preferences)
      setError(writeError.message)
      setSaving(false)
      return false
    }
    setSaving(false)
    return true
  }, [user?.id,preferences,saving,loading,timeZoneAvailable])

  const value=useMemo<PreferencesContext>(()=>({
    preferences,loading,saving,timeZoneAvailable,error,save,
  }),[preferences,loading,saving,timeZoneAvailable,error,save])
  return <Context.Provider value={value}>{children}</Context.Provider>
}
export function useGamePreferences() {
  const context=useContext(Context)
  if(!context) throw new Error('useGamePreferences requires GamePreferencesProvider')
  return context
}

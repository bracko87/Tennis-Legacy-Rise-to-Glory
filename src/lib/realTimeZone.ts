/** Real-world display only. Never apply this to the simulated calendar or clock. */
export const AUTO_TIME_ZONE = 'auto'
export const FALLBACK_TIME_ZONES = [
  'UTC', 'Europe/Berlin', 'Europe/Belgrade', 'Europe/London', 'Europe/Paris',
  'Europe/Rome', 'Europe/Madrid', 'Europe/Lisbon', 'Europe/Moscow', 'Europe/Istanbul',
  'America/New_York', 'America/Chicago', 'America/Denver', 'America/Los_Angeles',
  'America/Toronto', 'America/Mexico_City', 'America/Sao_Paulo', 'America/Argentina/Buenos_Aires',
  'Africa/Cairo', 'Africa/Johannesburg', 'Asia/Dubai', 'Asia/Kolkata', 'Asia/Singapore',
  'Asia/Shanghai', 'Asia/Tokyo', 'Asia/Seoul', 'Australia/Sydney', 'Pacific/Auckland',
]

export function isValidTimeZone(value: unknown): value is string {
  if (typeof value !== 'string' || value.length > 128 || !value) return false
  if (value === AUTO_TIME_ZONE) return true
  if (value !== 'UTC' && !/^[A-Za-z_]+(\/[A-Za-z0-9_+\-]+)+$/.test(value)) return false
  try { new Intl.DateTimeFormat('en', { timeZone: value }); return true }
  catch { return false }
}

export function browserTimeZone(): string {
  const detected = Intl.DateTimeFormat().resolvedOptions().timeZone
  return isValidTimeZone(detected) && detected !== AUTO_TIME_ZONE ? detected : 'UTC'
}

export function resolveRealTimeZone(preference: unknown): string {
  return isValidTimeZone(preference) && preference !== AUTO_TIME_ZONE ? preference : browserTimeZone()
}

export function realTimeZoneOptions(selected: string): string[] {
  const intl = Intl as typeof Intl & { supportedValuesOf?: (key: 'timeZone') => string[] }
  const supported = typeof intl.supportedValuesOf === 'function' ? intl.supportedValuesOf('timeZone') : []
  return [...new Set([...supported, ...FALLBACK_TIME_ZONES, browserTimeZone(), selected])]
    .filter(zone => zone !== AUTO_TIME_ZONE && isValidTimeZone(zone)).sort()
}

export function formatRealTimestamp(value: Date | string | number, localeTag: string, preference: unknown, options?: Intl.DateTimeFormatOptions): string {
  const date = value instanceof Date ? value : new Date(value)
  if (!Number.isFinite(date.getTime())) return '—'
  const { timeZoneName: _timeZoneName, timeZone: _timeZone, ...display } = options ?? {}
  return new Intl.DateTimeFormat(localeTag, { ...display, hourCycle: 'h23', timeZone: resolveRealTimeZone(preference) }).format(date)
}

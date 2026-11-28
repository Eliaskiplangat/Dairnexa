/**
 * Kenya is UTC+3 all year with no daylight saving, so "today" is a fixed offset, and it
 * matches the server's own idea of today. Dates are plain YYYY-MM-DD strings.
 */

const EAT_OFFSET_MS = 3 * 60 * 60 * 1000

export type MilkSession = 'morning' | 'midday' | 'evening'

/** A Date whose UTC getters read as Kenya wall-clock time. */
function inKenya(now: Date): Date {
  return new Date(now.getTime() + EAT_OFFSET_MS)
}

export function todayEAT(now: Date = new Date()): string {
  return inKenya(now).toISOString().slice(0, 10)
}

export function hourEAT(now: Date = new Date()): number {
  return inKenya(now).getUTCHours()
}

/** Which milking it probably is right now. */
export function defaultSession(now: Date = new Date()): MilkSession {
  const hour = hourEAT(now)
  if (hour < 10) return 'morning'
  if (hour < 15) return 'midday'
  return 'evening'
}

export function addDays(date: string, days: number): string {
  const d = new Date(`${date}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() + days)
  return d.toISOString().slice(0, 10)
}

export function isIsoDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false
  const d = new Date(`${value}T00:00:00Z`)
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === value
}

export function formatDay(date: string, language: 'en' | 'sw'): string {
  const d = new Date(`${date}T12:00:00Z`)
  return d.toLocaleDateString(language === 'sw' ? 'sw-KE' : 'en-KE', {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
    timeZone: 'UTC',
  })
}

/** Whole days from `from` to `date`: negative when `date` is in the past. */
export function daysUntil(date: string, from: string): number {
  return Math.round((Date.parse(`${date}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000)
}

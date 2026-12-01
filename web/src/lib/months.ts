import { todayEAT } from './dates'

/** A month is the string "YYYY-MM". */

export function isMonth(value: string | null | undefined): value is string {
  return typeof value === 'string' && /^\d{4}-(0[1-9]|1[0-2])$/.test(value)
}

export function currentMonth(now: Date = new Date()): string {
  return todayEAT(now).slice(0, 7)
}

/** First and last day of the month, as dates, for range queries. */
export function monthRange(month: string): { from: string; to: string } {
  const [year, number] = month.split('-').map(Number) as [number, number]
  const lastDay = new Date(Date.UTC(year, number, 0)).getUTCDate()
  return { from: `${month}-01`, to: `${month}-${String(lastDay).padStart(2, '0')}` }
}

export function shiftMonth(month: string, delta: number): string {
  const [year, number] = month.split('-').map(Number) as [number, number]
  const shifted = new Date(Date.UTC(year, number - 1 + delta, 1))
  return shifted.toISOString().slice(0, 7)
}

export function formatMonth(month: string, language: 'en' | 'sw'): string {
  return new Date(`${month}-01T12:00:00Z`).toLocaleDateString(language === 'sw' ? 'sw-KE' : 'en-KE', {
    month: 'long',
    year: 'numeric',
    timeZone: 'UTC',
  })
}

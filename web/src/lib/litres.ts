/**
 * Litres travel as decimal strings ("12.5"), as on the server. Arithmetic is done in
 * whole hundredths of a litre so sums never pick up floating point error.
 */

/** Largest single record the server accepts is just under 100 litres. */
const MAX_HUNDREDTHS = 9999

/**
 * Validates what a farmer types for one milk record. Accepts "12", "12.5", "12,5".
 * Returns a normalized string ("12.5"), or null if it is not a sensible amount.
 */
export function parseLitres(input: string): string | null {
  const s = input.trim().replace(',', '.')
  if (!/^(\d{1,2}(\.\d{1,2})?|\.\d{1,2})$/.test(s)) return null

  const hundredths = toHundredths(s)
  if (hundredths <= 0 || hundredths > MAX_HUNDREDTHS) return null

  return fromHundredths(hundredths)
}

/** "12.5" -> 1250. Reads at most two decimals; more are truncated. */
export function toHundredths(litres: string): number {
  const [whole = '0', fraction = ''] = litres.split('.')
  return Number(whole || '0') * 100 + Number(fraction.padEnd(2, '0').slice(0, 2))
}

/** 1250 -> "12.5", 1200 -> "12", 1205 -> "12.05" */
export function fromHundredths(hundredths: number): string {
  const whole = Math.floor(hundredths / 100)
  const fraction = hundredths % 100
  if (fraction === 0) return String(whole)
  const digits = String(fraction).padStart(2, '0').replace(/0$/, '')
  return `${whole}.${digits}`
}

export function sumLitres(values: string[]): string {
  return fromHundredths(values.reduce((total, value) => total + toHundredths(value), 0))
}

/** The server sends "12.50"; show "12.5". */
export function formatLitres(litres: string): string {
  return fromHundredths(toHundredths(litres))
}

/**
 * Litres travel as decimal strings ("12.5"), as on the server. Arithmetic is done in
 * whole hundredths of a litre so sums never pick up floating point error.
 */

/** A single milk record is just under 100 litres; a sale can be a whole day's milk or more. */
const MAX_MILK_RECORD = 9_999
const MAX_SALE = 9_999_999

/**
 * Reads a positive decimal with at most two decimals, up to `maxHundredths`.
 * Accepts "12", "12.5", "12,5". Returns a normalized string ("12.5") or null.
 */
function parseDecimal(input: string, maxHundredths: number): string | null {
  const s = input.trim().replace(',', '.')
  if (!/^(\d{1,5}(\.\d{1,2})?|\.\d{1,2})$/.test(s)) return null

  const hundredths = toHundredths(s)
  if (hundredths <= 0 || hundredths > maxHundredths) return null

  return fromHundredths(hundredths)
}

/** Litres for one milk record: 0.01 to 99.99. */
export function parseLitres(input: string): string | null {
  return parseDecimal(input, MAX_MILK_RECORD)
}

/** Litres for one sale: 0.01 to 99,999.99. */
export function parseSaleLitres(input: string): string | null {
  return parseDecimal(input, MAX_SALE)
}

/** A quantity of feed (50 kg, 2.5 bags): 0.01 to 99,999.99. */
export function parseQuantity(input: string): string | null {
  return parseDecimal(input, MAX_SALE)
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

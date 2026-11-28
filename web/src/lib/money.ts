/**
 * Money is always whole cents (KES x 100), never a float, exactly as on the server.
 */

/**
 * Turns what a farmer types ("45", "45.5", "45,50", "KES 1,200") into cents.
 * Returns null when it is not a valid amount, rather than guessing.
 */
export function parseKes(input: string): number | null {
  const s = input
    .trim()
    .replace(/\s+/g, '')
    .replace(/^(kes|ksh|kshs)\.?/i, '')

  if (s === '' || /[^0-9.,]/.test(s)) return null

  const lastDot = s.lastIndexOf('.')
  const lastComma = s.lastIndexOf(',')

  let decimalSeparator: '.' | ',' | null = null
  if (lastDot !== -1 && lastComma !== -1) {
    decimalSeparator = lastDot > lastComma ? '.' : ','
  } else if (lastDot !== -1) {
    decimalSeparator = '.'
  } else if (lastComma !== -1) {
    // "45,5" and "45,50" are decimals; "1,200" is a thousands separator.
    decimalSeparator = /,\d{1,2}$/.test(s) && s.indexOf(',') === lastComma ? ',' : null
  }

  let integerPart = s
  let fractionPart = ''
  if (decimalSeparator) {
    const index = s.lastIndexOf(decimalSeparator)
    integerPart = s.slice(0, index)
    fractionPart = s.slice(index + 1)
  }

  // Separators left in the whole part must be proper thousands groups: 1,200 or 1.200.500
  if (integerPart !== '' && !/^(\d+|\d{1,3}([.,]\d{3})+)$/.test(integerPart)) return null
  integerPart = integerPart.replace(/[.,]/g, '')

  if (!/^\d*$/.test(fractionPart) || fractionPart.length > 2) return null
  if (integerPart === '' && fractionPart === '') return null

  const whole = integerPart === '' ? 0 : Number(integerPart)
  const cents = whole * 100 + Number(fractionPart.padEnd(2, '0') || '0')

  return Number.isSafeInteger(cents) ? cents : null
}

/** 4550 -> "KES 45.50", 450000 -> "KES 4,500", -80000 -> "-KES 800" */
export function formatKes(cents: number): string {
  const negative = cents < 0
  const absolute = Math.abs(cents)
  const whole = Math.floor(absolute / 100)
  const fraction = absolute % 100

  const grouped = String(whole).replace(/\B(?=(\d{3})+(?!\d))/g, ',')
  const text = fraction === 0 ? grouped : `${grouped}.${String(fraction).padStart(2, '0')}`

  return `${negative ? '-' : ''}KES ${text}`
}

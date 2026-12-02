import { toHundredths } from './litres'

/**
 * What a sale is worth: litres x price per litre, in whole cents, rounded half up.
 * This is the same rule the server applies (Decimal.round, half up). Done in whole
 * hundredths of a litre, so it is exact: no floating point.
 */
export function saleAmountCents(litres: string, priceCents: number): number {
  return Math.floor((toHundredths(litres) * priceCents + 50) / 100)
}

export type PaymentStatus = 'unpaid' | 'partial' | 'paid'

export interface Payable {
  amount_cents: number
  paid_cents: number
}

export function paymentStatus(sale: Payable): PaymentStatus {
  if (sale.paid_cents >= sale.amount_cents) return 'paid'
  if (sale.paid_cents === 0) return 'unpaid'
  return 'partial'
}

/** Still owed on a sale. Never negative. */
export function balanceCents(sale: Payable): number {
  return Math.max(0, sale.amount_cents - sale.paid_cents)
}

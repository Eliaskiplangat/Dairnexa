import { describe, expect, it } from 'vitest'
import { balanceCents, paymentStatus, saleAmountCents } from './sales'

describe('saleAmountCents', () => {
  // The first two are the same cases the server's own tests use.
  it.each([
    ['100', 4500, 450_000],
    ['12.5', 4550, 56_875],
    ['12.55', 4550, 57_103], // 57,102.5 rounds up
    ['12.54', 4550, 57_057], // 57,057.0 exact
    ['0.01', 4550, 46], // 45.5 rounds up
    ['0.01', 4549, 45], // 45.49 rounds down
    ['1', 0, 0],
    ['99999.99', 100_000, 9_999_999_000],
    ['3', 3333, 9_999],
    ['0.5', 1, 1], // 0.5 rounds up
    ['0.49', 1, 0],
  ])('%s litres at %i cents is %i cents', (litres, price, expected) => {
    expect(saleAmountCents(litres, price)).toBe(expected)
  })

  it('is exact where floating point would not be', () => {
    // 1.15 L at 100 cents: in floating point 1.15 * 100 = 114.99999999999999
    expect(saleAmountCents('1.15', 100)).toBe(115)
    expect(saleAmountCents('4.35', 100)).toBe(435)
  })
})

describe('paymentStatus', () => {
  it.each([
    [450_000, 0, 'unpaid'],
    [450_000, 100_000, 'partial'],
    [450_000, 449_999, 'partial'],
    [450_000, 450_000, 'paid'],
    [0, 0, 'paid'],
  ])('amount %i with %i paid is %s', (amount, paid, status) => {
    expect(paymentStatus({ amount_cents: amount, paid_cents: paid })).toBe(status)
  })
})

describe('balanceCents', () => {
  it('is what is still owed, never negative', () => {
    expect(balanceCents({ amount_cents: 450_000, paid_cents: 100_000 })).toBe(350_000)
    expect(balanceCents({ amount_cents: 450_000, paid_cents: 450_000 })).toBe(0)
    expect(balanceCents({ amount_cents: 450_000, paid_cents: 500_000 })).toBe(0)
  })
})

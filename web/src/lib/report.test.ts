import { describe, expect, it } from 'vitest'
import { buildReport } from './report'

const milk = (litres: string) => ({ litres })
const sale = (litres: string, amount_cents: number) => ({ litres, amount_cents })
const expense = (category: 'feed' | 'vet' | 'labour' | 'transport' | 'other', amount_cents: number) => ({ category, amount_cents })

describe('buildReport', () => {
  // The same month the server's own report test uses: 150 L produced, 100 L sold for
  // KES 4,500, KES 1,500 of feed and KES 500 of vet. The answers must match.
  it('matches the server for the same month', () => {
    const report = buildReport(
      '2026-11',
      [milk('60'), milk('40'), milk('50')],
      [sale('100', 450_000)],
      [expense('feed', 150_000), expense('vet', 50_000)],
      [{ amount_cents: 450_000, paid_cents: 0 }],
    )

    expect(report).toMatchObject({
      month: '2026-11',
      litresProduced: '150',
      litresSold: '100',
      incomeCents: 450_000,
      expensesCents: 200_000,
      profitCents: 250_000,
      feedCostCents: 150_000,
      feedCostPerLitreCents: 1000, // KES 10 per litre
    })
    expect(report.byCategory).toEqual({ feed: 150_000, vet: 50_000, labour: 0, transport: 0, other: 0 })
  })

  it('an empty month is all zeros, with no cost per litre', () => {
    const report = buildReport('2026-01', [], [], [], [])
    expect(report).toMatchObject({
      litresProduced: '0',
      litresSold: '0',
      incomeCents: 0,
      expensesCents: 0,
      profitCents: 0,
      feedCostPerLitreCents: null,
      outstandingCents: 0,
    })
  })

  it('a loss is a negative profit', () => {
    const report = buildReport('2026-11', [], [], [expense('feed', 80_000)], [])
    expect(report.profitCents).toBe(-80_000)
  })

  it('feed cost per litre rounds half up to a whole cent', () => {
    // 100 cents of feed over 3 litres = 33.33 -> 33
    expect(buildReport('2026-11', [milk('3')], [], [expense('feed', 100)], []).feedCostPerLitreCents).toBe(33)
    // 100 cents over 4 litres = 25
    expect(buildReport('2026-11', [milk('4')], [], [expense('feed', 100)], []).feedCostPerLitreCents).toBe(25)
    // 1 cent over 2 litres = 0.5 -> 1
    expect(buildReport('2026-11', [milk('2')], [], [expense('feed', 1)], []).feedCostPerLitreCents).toBe(1)
  })

  it('feed cost per litre is 0, not missing, when milk was recorded but no feed bought', () => {
    expect(buildReport('2026-11', [milk('10')], [], [], []).feedCostPerLitreCents).toBe(0)
  })

  it('adds up fractional litres exactly', () => {
    const report = buildReport('2026-11', [milk('0.1'), milk('0.2')], [], [], [])
    expect(report.litresProduced).toBe('0.3')
  })

  it('outstanding is what buyers still owe across all sales, never negative', () => {
    const report = buildReport(
      '2026-11',
      [],
      [],
      [],
      [
        { amount_cents: 450_000, paid_cents: 100_000 },
        { amount_cents: 225_000, paid_cents: 225_000 },
        { amount_cents: 100_000, paid_cents: 120_000 },
      ],
    )
    expect(report.outstandingCents).toBe(350_000)
  })
})

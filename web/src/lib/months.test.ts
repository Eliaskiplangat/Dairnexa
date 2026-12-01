import { describe, expect, it } from 'vitest'
import { currentMonth, formatMonth, isMonth, monthRange, shiftMonth } from './months'

describe('months', () => {
  it('recognises a valid month', () => {
    expect(isMonth('2026-11')).toBe(true)
    expect(isMonth('2026-13')).toBe(false)
    expect(isMonth('2026-00')).toBe(false)
    expect(isMonth('2026-1')).toBe(false)
    expect(isMonth('2026-11-01')).toBe(false)
    expect(isMonth(null)).toBe(false)
  })

  it('knows the first and last day, including leap years', () => {
    expect(monthRange('2026-11')).toEqual({ from: '2026-11-01', to: '2026-11-30' })
    expect(monthRange('2026-12')).toEqual({ from: '2026-12-01', to: '2026-12-31' })
    expect(monthRange('2026-02')).toEqual({ from: '2026-02-01', to: '2026-02-28' })
    expect(monthRange('2028-02')).toEqual({ from: '2028-02-01', to: '2028-02-29' })
  })

  it('moves between months across year boundaries', () => {
    expect(shiftMonth('2026-11', 1)).toBe('2026-12')
    expect(shiftMonth('2026-12', 1)).toBe('2027-01')
    expect(shiftMonth('2027-01', -1)).toBe('2026-12')
    expect(shiftMonth('2026-11', -12)).toBe('2025-11')
    expect(shiftMonth('2026-11', 0)).toBe('2026-11')
  })

  it('uses Kenya time for the current month', () => {
    expect(currentMonth(new Date('2026-11-30T20:59:00Z'))).toBe('2026-11')
    expect(currentMonth(new Date('2026-11-30T21:00:00Z'))).toBe('2026-12')
  })

  it('names the month for display', () => {
    expect(formatMonth('2026-11', 'en')).toMatch(/2026/)
  })
})

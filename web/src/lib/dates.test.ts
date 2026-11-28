import { describe, expect, it } from 'vitest'
import { addDays, defaultSession, formatDay, hourEAT, isIsoDate, todayEAT } from './dates'

describe('Kenya time', () => {
  it('is three hours ahead of UTC', () => {
    expect(hourEAT(new Date('2026-11-25T06:00:00Z'))).toBe(9)
  })

  it('rolls over to the next day at 21:00 UTC', () => {
    expect(todayEAT(new Date('2026-11-25T20:59:00Z'))).toBe('2026-11-25')
    expect(todayEAT(new Date('2026-11-25T21:00:00Z'))).toBe('2026-11-26')
  })

  it('handles year boundaries', () => {
    expect(todayEAT(new Date('2026-12-31T22:00:00Z'))).toBe('2027-01-01')
  })
})

describe('defaultSession', () => {
  it.each([
    ['2026-11-25T02:00:00Z', 'morning'], // 05:00 EAT
    ['2026-11-25T06:59:00Z', 'morning'], // 09:59
    ['2026-11-25T07:00:00Z', 'midday'], // 10:00
    ['2026-11-25T11:59:00Z', 'midday'], // 14:59
    ['2026-11-25T12:00:00Z', 'evening'], // 15:00
    ['2026-11-25T20:00:00Z', 'evening'], // 23:00
  ])('at %s it is %s', (time, session) => {
    expect(defaultSession(new Date(time))).toBe(session)
  })
})

describe('dates', () => {
  it('adds and subtracts days across months and years', () => {
    expect(addDays('2026-11-30', 1)).toBe('2026-12-01')
    expect(addDays('2026-12-31', 1)).toBe('2027-01-01')
    expect(addDays('2026-03-01', -1)).toBe('2026-02-28')
    expect(addDays('2028-03-01', -1)).toBe('2028-02-29')
  })

  it('validates ISO dates', () => {
    expect(isIsoDate('2026-11-25')).toBe(true)
    expect(isIsoDate('2026-02-30')).toBe(false)
    expect(isIsoDate('25/11/2026')).toBe(false)
    expect(isIsoDate('')).toBe(false)
  })

  it('formats a day for display', () => {
    expect(formatDay('2026-11-25', 'en')).toMatch(/25/)
  })
})

describe('daysUntil', () => {
  it('counts whole days either way', async () => {
    const { daysUntil } = await import('./dates')
    expect(daysUntil('2026-11-30', '2026-11-25')).toBe(5)
    expect(daysUntil('2026-11-20', '2026-11-25')).toBe(-5)
    expect(daysUntil('2026-11-25', '2026-11-25')).toBe(0)
    expect(daysUntil('2027-01-01', '2026-12-31')).toBe(1)
  })
})

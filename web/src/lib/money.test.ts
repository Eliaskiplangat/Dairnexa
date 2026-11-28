import { describe, expect, it } from 'vitest'
import { formatKes, parseKes } from './money'

describe('parseKes', () => {
  it.each([
    ['45', 4500],
    ['45.5', 4550],
    ['45.50', 4550],
    ['45,5', 4550],
    ['45,50', 4550],
    ['0.05', 5],
    ['.5', 50],
    [',45', 45],
    ['1,200', 120000],
    ['1,200.50', 120050],
    ['1.200,50', 120050],
    ['1,200,500', 120050000],
    ['KES 45', 4500],
    ['ksh 45.50', 4550],
    ['  45  ', 4500],
    ['4 500', 450000],
  ])('reads %j as %i cents', (input, cents) => {
    expect(parseKes(input)).toBe(cents)
  })

  it.each(['', '   ', 'abc', '45.555', '4,5,5x', '-5', '1e3', '.', ',', 'KES', '45..5', '1.200', '1,20,5', '12,,5'])(
    'rejects %j',
    (input) => {
      expect(parseKes(input)).toBeNull()
    },
  )

  it('rejects amounts too large to be exact', () => {
    expect(parseKes('99999999999999999999')).toBeNull()
  })

  it('never goes through floating point', () => {
    // 1.15 * 100 === 114.99999999999999 in floating point
    expect(parseKes('1.15')).toBe(115)
    expect(parseKes('4.35')).toBe(435)
    expect(parseKes('0.29')).toBe(29)
  })
})

describe('formatKes', () => {
  it.each([
    [0, 'KES 0'],
    [4500, 'KES 45'],
    [4550, 'KES 45.50'],
    [5, 'KES 0.05'],
    [450000, 'KES 4,500'],
    [123456789, 'KES 1,234,567.89'],
    [-80000, '-KES 800'],
    [-5, '-KES 0.05'],
  ])('shows %i as %j', (cents, text) => {
    expect(formatKes(cents)).toBe(text)
  })

  it('round-trips with parseKes', () => {
    for (const cents of [0, 1, 99, 100, 4550, 120050, 99999999]) {
      expect(parseKes(formatKes(cents).replace('KES ', ''))).toBe(cents)
    }
  })
})

import { describe, expect, it } from 'vitest'
import { formatLitres, fromHundredths, parseLitres, sumLitres, toHundredths } from './litres'

describe('parseLitres', () => {
  it.each([
    ['12', '12'],
    ['12.5', '12.5'],
    ['12,5', '12.5'],
    ['12.50', '12.5'],
    ['12.05', '12.05'],
    ['0.5', '0.5'],
    ['.5', '0.5'],
    ['05', '5'],
    ['99.99', '99.99'],
    [' 8 ', '8'],
  ])('reads %j as %j', (input, expected) => {
    expect(parseLitres(input)).toBe(expected)
  })

  it.each(['', 'abc', '0', '0.00', '-1', '100', '100.5', '12.555', '1e2', '1,2,3', '12 5', '1.2.3'])(
    'rejects %j',
    (input) => {
      expect(parseLitres(input)).toBeNull()
    },
  )
})

describe('hundredths arithmetic', () => {
  it('converts both ways', () => {
    expect(toHundredths('12.5')).toBe(1250)
    expect(toHundredths('12')).toBe(1200)
    expect(toHundredths('12.05')).toBe(1205)
    expect(toHundredths('0.5')).toBe(50)
    expect(fromHundredths(1250)).toBe('12.5')
    expect(fromHundredths(1200)).toBe('12')
    expect(fromHundredths(1205)).toBe('12.05')
    expect(fromHundredths(5)).toBe('0.05')
  })

  it('sums without floating point error', () => {
    expect(sumLitres(['0.1', '0.2'])).toBe('0.3')
    expect(sumLitres(['12.5', '8.25', '10'])).toBe('30.75')
    expect(sumLitres([])).toBe('0')
  })

  it('totals can exceed one record limit', () => {
    expect(sumLitres(['99.99', '99.99'])).toBe('199.98')
  })

  it('formats server strings', () => {
    expect(formatLitres('12.50')).toBe('12.5')
    expect(formatLitres('100.00')).toBe('100')
    expect(formatLitres('18.50')).toBe('18.5')
  })
})

describe('larger amounts', () => {
  it('a sale can be far more than a single milk record', async () => {
    const { parseSaleLitres, parseQuantity, parseLitres } = await import('./litres')
    expect(parseLitres('150')).toBeNull()
    expect(parseSaleLitres('150')).toBe('150')
    expect(parseSaleLitres('1,250.5')).toBeNull() // a thousands separator is not a decimal
    expect(parseSaleLitres('1250.5')).toBe('1250.5')
    expect(parseSaleLitres('99999.99')).toBe('99999.99')
    expect(parseSaleLitres('100000')).toBeNull()
    expect(parseSaleLitres('0')).toBeNull()
    expect(parseQuantity('2.5')).toBe('2.5')
    expect(parseQuantity('50')).toBe('50')
    expect(parseQuantity('-1')).toBeNull()
  })
})

import { describe, expect, it } from 'vitest'
import { parseMpesaCode } from './mpesa'

describe('parseMpesaCode', () => {
  it.each([
    ['', null],
    ['   ', null],
  ])('treats %j as no code', (input, code) => {
    expect(parseMpesaCode(input)).toEqual({ ok: true, code })
  })

  it.each([
    ['QGH7XYZ123', 'QGH7XYZ123'],
    ['  qgh7xyz123 ', 'QGH7XYZ123'],
    ['ABCDEFGH', 'ABCDEFGH'],
    ['ABCDEFGH1234', 'ABCDEFGH1234'],
  ])('accepts %j', (input, code) => {
    expect(parseMpesaCode(input)).toEqual({ ok: true, code })
  })

  it.each(['ABC', 'ABCDEFG', 'ABCDEFGH12345', 'QGH7 XYZ123', 'QGH7-XYZ123', 'QGH7XYZ12!'])('refuses %j', (input) => {
    expect(parseMpesaCode(input)).toEqual({ ok: false })
  })
})

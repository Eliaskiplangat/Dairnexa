import { describe, expect, it } from 'vitest'
import { en, sw, type MessageKey } from './messages'
import { translate } from './index'

const keys = Object.keys(en) as MessageKey[]
const placeholders = (text: string) => [...text.matchAll(/\{(\w+)\}/g)].map((m) => m[1]).sort()

describe('translations', () => {
  it('Swahili has every key English has, and nothing extra', () => {
    expect(Object.keys(sw).sort()).toEqual([...keys].sort())
  })

  it('no string is empty', () => {
    for (const key of keys) {
      expect(en[key].trim(), `en ${key}`).not.toBe('')
      expect(sw[key].trim(), `sw ${key}`).not.toBe('')
    }
  })

  it('both languages use the same {placeholders}, or a value would be lost', () => {
    for (const key of keys) {
      expect(placeholders(sw[key]), key).toEqual(placeholders(en[key]))
    }
  })
})

describe('translate', () => {
  it('fills in placeholders', () => {
    expect(translate('en', 'home.hello', { name: 'Chepkoech' })).toBe('Hello, Chepkoech')
    expect(translate('sw', 'home.hello', { name: 'Chepkoech' })).toBe('Habari, Chepkoech')
  })

  it('shows a missing placeholder rather than "undefined"', () => {
    expect(translate('en', 'home.hello')).toBe('Hello, {name}')
    expect(translate('en', 'home.hello', {})).toBe('Hello, {name}')
  })

  it('accepts numbers', () => {
    expect(translate('en', 'sync.waiting', { n: 3 })).toBe('3 waiting')
  })
})

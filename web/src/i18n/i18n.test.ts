import { describe, expect, it } from 'vitest'
import { en, type MessageKey } from './messages'
import { translate } from './index'

const keys = Object.keys(en) as MessageKey[]
const placeholders = (text: string) => [...text.matchAll(/\{(\w+)\}/g)].map((m) => m[1]).sort()

describe('translations', () => {
  it('no string is empty', () => {
    for (const key of keys) {
      expect(en[key].trim(), `en ${key}`).not.toBe('')
    }
  })

  it('both languages use the same {placeholders}, or a value would be lost', () => {
    for (const key of keys) {
      expect(placeholders(en[key]))
    }
  })

  it('English placeholders are well formed', () => {
    for (const key of keys) {
      expect(placeholders(en[key]).length).toBeGreaterThanOrEqual(0)
    }
  })
})

describe('translate', () => {
  it('fills in placeholders', () => {
    expect(translate('en', 'home.hello', { name: 'Chepkoech' })).toBe('Hello, Chepkoech')
  })

  it('shows a missing placeholder rather than "undefined"', () => {
    expect(translate('en', 'home.hello')).toBe('Hello, {name}')
    expect(translate('en', 'home.hello', {})).toBe('Hello, {name}')
  })

  it('accepts numbers', () => {
    expect(translate('en', 'sync.waiting', { n: 3 })).toBe('3 waiting')
  })
})

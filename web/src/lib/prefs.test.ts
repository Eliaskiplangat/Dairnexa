import { beforeEach, describe, expect, it } from 'vitest'
import { loadLastPrice, saveLastPrice } from './prefs'

beforeEach(() => localStorage.clear())

describe('remembered price', () => {
  it('is empty until one has been used', () => {
    expect(loadLastPrice('farm-1')).toBe('')
  })

  it('remembers the last price per farm', () => {
    saveLastPrice('farm-1', '45')
    saveLastPrice('farm-2', '50.5')
    expect(loadLastPrice('farm-1')).toBe('45')
    expect(loadLastPrice('farm-2')).toBe('50.5')
  })
})

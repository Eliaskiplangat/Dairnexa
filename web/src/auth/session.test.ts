import { beforeEach, describe, expect, it } from 'vitest'
import { chooseFarmId, clearSession, loadSession, saveSession, type Session } from './session'

const session: Session = {
  token: 'tok',
  user: { id: 'u-1', phone: '+254712345678', name: 'Elias', language: 'en' },
  farms: [
    { id: 'f-1', name: 'A', location: null, role: 'owner' },
    { id: 'f-2', name: 'B', location: null, role: 'worker' },
  ],
  farmId: 'f-2',
}

beforeEach(() => localStorage.clear())

describe('session storage', () => {
  it('round-trips', () => {
    saveSession(session)
    expect(loadSession()).toEqual(session)
  })

  it('is empty after clearing', () => {
    saveSession(session)
    clearSession()
    expect(loadSession()).toBeNull()
  })

  it('treats corrupt data as signed out instead of crashing', () => {
    localStorage.setItem('dairnexa.session', '{not json')
    expect(loadSession()).toBeNull()
    localStorage.setItem('dairnexa.session', '{"foo":1}')
    expect(loadSession()).toBeNull()
  })
})

describe('chooseFarmId', () => {
  it('keeps the remembered farm', () => {
    expect(chooseFarmId(session)).toBe('f-2')
  })

  it('falls back to the first farm if the remembered one is gone', () => {
    expect(chooseFarmId({ ...session, farmId: 'f-gone' })).toBe('f-1')
  })

  it('is null when there are no farms yet', () => {
    expect(chooseFarmId({ farms: [], farmId: null })).toBeNull()
  })
})

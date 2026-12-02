import type { Role } from '../lib/permissions'

/** Who is signed in on this phone. Kept in localStorage so it survives restarts. */

export interface FarmSummary {
  id: string
  name: string
  location: string | null
  role: Role
}

export interface UserSummary {
  id: string
  phone: string
  name: string | null
  language: 'en'
}

export interface Session {
  token: string
  user: UserSummary
  farms: FarmSummary[]
  /** The farm being worked on. */
  farmId: string | null
}

const KEY = 'dairnexa.session'

export function loadSession(): Session | null {
  try {
    const raw = localStorage.getItem(KEY)
    if (!raw) return null
    const parsed = JSON.parse(raw) as Session
    if (parsed?.user) parsed.user.language = 'en'
    return parsed?.token && parsed.user ? parsed : null
  } catch {
    return null
  }
}

export function saveSession(session: Session): void {
  try {
    localStorage.setItem(KEY, JSON.stringify(session))
  } catch {
    // If storage is full or blocked the person simply has to sign in again next time.
  }
}

export function clearSession(): void {
  try {
    localStorage.removeItem(KEY)
  } catch {
    // nothing to clear
  }
}

/** Picks the farm to open: the remembered one if it still exists, else the first. */
export function chooseFarmId(session: Pick<Session, 'farms' | 'farmId'>): string | null {
  if (session.farmId && session.farms.some((farm) => farm.id === session.farmId)) return session.farmId
  return session.farms[0]?.id ?? null
}

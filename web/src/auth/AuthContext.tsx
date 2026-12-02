import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { createApiClient } from '../api/client'
import { createAuthApi, type AuthApi } from '../api/authApi'
import { createSyncApi } from '../api/syncApi'
import { createPaymentsApi, type PaymentsApi } from '../api/paymentsApi'
import { createBudgetApi, type BudgetApi } from '../api/budgetApi'
import type { Role } from '../lib/permissions'
import type { SyncApi } from '../sync/types'
import { chooseFarmId, clearSession, loadSession, saveSession, type FarmSummary, type Session, type UserSummary } from './session'

/** The two things that talk to the server. Tests replace them with fakes. */
export interface Services {
  auth: AuthApi
  sync: SyncApi
  budget?: BudgetApi
  payments?: PaymentsApi
}

interface AuthValue {
  session: Session | null
  services: Services
  signIn: (session: Session) => void
  update: (change: (session: Session) => Session) => void
  setFarm: (farmId: string) => void
  addFarm: (farm: FarmSummary) => void
  updateUser: (change: Partial<UserSummary>) => void
  signOut: () => Promise<void>
}

const AuthContext = createContext<AuthValue | null>(null)

function defaultServices(getToken: () => string | null): Services {
  const client = createApiClient({ getToken })
  return { auth: createAuthApi(client), sync: createSyncApi(client), budget: createBudgetApi(client), payments: createPaymentsApi(client) }
}

interface Props {
  children: ReactNode
  /** For tests. */
  services?: Services
  /** For tests. `undefined` means "read it from storage". */
  initialSession?: Session | null
}

export function AuthProvider({ children, services: provided, initialSession }: Props) {
  const [session, setSessionState] = useState<Session | null>(() =>
    initialSession === undefined ? loadSession() : initialSession,
  )

  // Refs so that callbacks and the API client always see the latest values.
  const sessionRef = useRef(session)
  const tokenRef = useRef<string | null>(session?.token ?? null)

  const services = useMemo(() => provided ?? defaultServices(() => tokenRef.current), [provided])

  const setSession = useCallback((next: Session | null) => {
    sessionRef.current = next
    tokenRef.current = next?.token ?? null
    setSessionState(next)
    if (next) saveSession(next)
    else clearSession()
  }, [])

  const update = useCallback(
    (change: (session: Session) => Session) => {
      if (sessionRef.current) setSession(change(sessionRef.current))
    },
    [setSession],
  )

  // Keep the farm list and roles fresh whenever the app opens or someone signs in.
  const token = session?.token
  useEffect(() => {
    if (!token) return
    let cancelled = false

    void services.auth.me().then((result) => {
      if (cancelled || !result.ok) return
      const { user, farms } = result.data
      update((current) => {
        const next = {
          ...current,
          user: { id: user.id, phone: user.phone, name: user.name ?? null, language: 'en' as const },
          farms: farms.map((farm) => ({
            id: farm.id,
            name: farm.name,
            location: farm.location ?? null,
            role: farm.role as Role,
          })),
        }
        return { ...next, farmId: chooseFarmId(next) }
      })
    })

    return () => {
      cancelled = true
    }
  }, [token, services, update])

  const value = useMemo<AuthValue>(
    () => ({
      session,
      services,
      signIn: setSession,
      update,
      setFarm: (farmId) => update((current) => ({ ...current, farmId })),
      addFarm: (farm) =>
        update((current) => ({ ...current, farms: [...current.farms.filter((f) => f.id !== farm.id), farm], farmId: farm.id })),
      updateUser: (change) => update((current) => ({ ...current, user: { ...current.user, ...change } })),
      signOut: async () => {
        // Best effort: if offline the token simply expires on its own. Data on the phone
        // (including anything not yet sent) is kept.
        await services.auth.logout()
        setSession(null)
      },
    }),
    [session, services, setSession, update],
  )

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}

export function useOptionalAuth(): AuthValue | null {
  return useContext(AuthContext)
}

export function useAuth(): AuthValue {
  const value = useContext(AuthContext)
  if (!value) throw new Error('useAuth must be used inside <AuthProvider>')
  return value
}

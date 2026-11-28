import { createContext, useContext, useSyncExternalStore } from 'react'
import type { FarmSummary } from '../auth/session'
import type { FarmDB } from '../db/db'
import { can, type Permission } from '../lib/permissions'
import type { SyncController, SyncState } from '../sync/controller'

/** Everything a screen needs to work on the current farm. */
export interface FarmValue {
  farm: FarmSummary
  db: FarmDB
  sync: SyncController
}

export const FarmContext = createContext<FarmValue | null>(null)

export function useFarm(): FarmValue {
  const value = useContext(FarmContext)
  if (!value) throw new Error('useFarm must be used inside a farm')
  return value
}

export function useCan(permission: Permission): boolean {
  return can(useFarm().farm.role, permission)
}

export function useSyncState(): SyncState {
  const { sync } = useFarm()
  return useSyncExternalStore(sync.subscribe, sync.getState)
}

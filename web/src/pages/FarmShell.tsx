import { useEffect, useMemo } from 'react'
import { Navigate } from 'react-router-dom'
import { useAuth } from '../auth/AuthContext'
import { chooseFarmId, type FarmSummary } from '../auth/session'
import { Layout } from '../components/Layout'
import { getFarmDb } from '../db/db'
import { FarmContext } from '../farm/FarmContext'
import { createSyncController } from '../sync/controller'
import type { SyncApi } from '../sync/types'

/**
 * Everything inside a farm: opens that farm's local database and keeps it in sync.
 * Remounts when the farm changes, so one farm's data never leaks into another's screens.
 */
export function FarmShell() {
  const { session, services } = useAuth()

  if (!session) return <Navigate to="/login" replace />

  const farm = session.farms.find((f) => f.id === chooseFarmId(session))
  if (!farm) return <Navigate to="/onboarding" replace />

  return <OpenFarm key={farm.id} farm={farm} syncApi={services.sync} />
}

function OpenFarm({ farm, syncApi }: { farm: FarmSummary; syncApi: SyncApi }) {
  const db = useMemo(() => getFarmDb(farm.id), [farm.id])
  const sync = useMemo(() => createSyncController({ db, farmId: farm.id, api: syncApi }), [db, farm.id, syncApi])

  useEffect(() => {
    sync.start()
    return () => sync.stop()
  }, [sync])

  const value = useMemo(() => ({ farm, db, sync }), [farm, db, sync])

  return (
    <FarmContext.Provider value={value}>
      <Layout />
    </FarmContext.Provider>
  )
}

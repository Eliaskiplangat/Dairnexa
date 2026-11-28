import { getLastSyncedAt, type FarmDB } from '../db/db'
import { onLocalChange } from '../db/repo'
import { syncOnce } from './engine'
import type { SyncApi, SyncOutcome } from './types'

export type SyncStatus = 'idle' | 'syncing' | 'offline' | 'error' | 'unauthorized'

export interface SyncState {
  status: SyncStatus
  lastSyncedAt: number | null
  lastOutcome: SyncOutcome | null
}

export interface SyncController {
  getState(): SyncState
  subscribe(listener: () => void): () => void
  /** Ask for a sync soon. A burst of calls becomes one sync. */
  request(): void
  /** Sync right now, e.g. the "Sync now" button. */
  syncNow(): Promise<SyncOutcome>
  start(): void
  stop(): void
}

export interface ControllerOptions {
  db: FarmDB
  farmId: string
  api: SyncApi
  /** Wait this long after the last request, so saving several records syncs once. */
  debounceMs?: number
  /** While the app is open, check for changes this often. */
  intervalMs?: number
  /** For tests. */
  run?: typeof syncOnce
}

/**
 * Decides WHEN to sync. The engine decides what to do.
 *
 * It syncs shortly after the person saves something, when the connection comes back,
 * when the app returns to the foreground, and on a timer while it is open. Only one sync
 * runs at a time; a request that arrives mid-sync makes it run once more afterwards.
 */
export function createSyncController(options: ControllerOptions): SyncController {
  const { db, farmId, api } = options
  const debounceMs = options.debounceMs ?? 300
  const intervalMs = options.intervalMs ?? 60_000
  const run = options.run ?? syncOnce

  let state: SyncState = { status: 'idle', lastSyncedAt: null, lastOutcome: null }
  const listeners = new Set<() => void>()

  let running: Promise<SyncOutcome> | null = null
  let again = false
  let debounceTimer: ReturnType<typeof setTimeout> | null = null
  let intervalTimer: ReturnType<typeof setInterval> | null = null
  let cleanups: Array<() => void> = []

  function setState(next: Partial<SyncState>) {
    state = { ...state, ...next }
    for (const listener of listeners) listener()
  }

  async function runOnce(): Promise<SyncOutcome> {
    setState({ status: 'syncing' })
    const outcome = await run(db, farmId, api)
    setState({
      status: outcome.status === 'ok' ? 'idle' : outcome.status,
      lastOutcome: outcome,
      lastSyncedAt: outcome.status === 'ok' ? await getLastSyncedAt(db) : state.lastSyncedAt,
    })
    return outcome
  }

  function syncNow(): Promise<SyncOutcome> {
    if (running) {
      again = true
      return running
    }

    running = (async () => {
      try {
        let outcome = await runOnce()
        // Changes made during the sync are picked up straight away, but only while
        // things are working, so a failing server is not hammered.
        for (let rounds = 0; again && outcome.status === 'ok' && rounds < 3; rounds++) {
          again = false
          outcome = await runOnce()
        }
        return outcome
      } finally {
        again = false
        running = null
      }
    })()

    return running
  }

  function request() {
    // A session that has expired cannot sync until the person signs in again.
    if (state.status === 'unauthorized') return

    if (debounceTimer) clearTimeout(debounceTimer)
    debounceTimer = setTimeout(() => {
      debounceTimer = null
      void syncNow()
    }, debounceMs)
  }

  function start() {
    stop()

    cleanups.push(onLocalChange(request))

    const onOnline = () => request()
    window.addEventListener('online', onOnline)
    cleanups.push(() => window.removeEventListener('online', onOnline))

    const onVisible = () => {
      if (document.visibilityState === 'visible') request()
    }
    document.addEventListener('visibilitychange', onVisible)
    cleanups.push(() => document.removeEventListener('visibilitychange', onVisible))

    intervalTimer = setInterval(() => {
      if (document.visibilityState === 'visible') request()
    }, intervalMs)

    request()
  }

  function stop() {
    for (const cleanup of cleanups) cleanup()
    cleanups = []
    if (debounceTimer) clearTimeout(debounceTimer)
    if (intervalTimer) clearInterval(intervalTimer)
    debounceTimer = null
    intervalTimer = null
  }

  return {
    getState: () => state,
    subscribe(listener) {
      listeners.add(listener)
      return () => {
        listeners.delete(listener)
      }
    },
    request,
    syncNow,
    start,
    stop,
  }
}

import { render } from '@testing-library/react'
import type { ReactElement } from 'react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { FarmContext } from '../farm/FarmContext'
import type { FarmSummary } from '../auth/session'
import { getFarmDb, type FarmDB } from '../db/db'
import { I18nProvider, type Language } from '../i18n'
import type { Role } from '../lib/permissions'
import type { SyncController, SyncState } from '../sync/controller'

let counter = 0

/** A controller that does nothing, so screen tests do not depend on syncing. */
export function stubSync(state: Partial<SyncState> = {}): SyncController {
  const full: SyncState = { status: 'idle', lastSyncedAt: null, lastOutcome: null, ...state }
  return {
    getState: () => full,
    subscribe: () => () => {},
    request: () => {},
    syncNow: async () => ({ status: 'ok', pushed: 0, rejected: 0, pulled: 0 }),
    start: () => {},
    stop: () => {},
  }
}

interface Options {
  role?: Role
  /** The route pattern the screen is mounted on, e.g. /herd/:id. */
  route?: string
  /** Where the router starts. */
  at?: string
  language?: Language
  /** Extra routes, to see where the screen navigates to. */
  extraRoutes?: ReactElement
  db?: FarmDB
  farmId?: string
}

/** Renders one screen inside a farm, with a fresh in-memory database. */
export function renderInFarm(ui: ReactElement, options: Options = {}) {
  counter += 1
  const db = options.db ?? getFarmDb(`ui-test-${counter}`)
  const farm: FarmSummary = { id: options.farmId ?? `ui-farm-${counter}`, name: 'Test Farm', location: null, role: options.role ?? 'owner' }
  const route = options.route ?? '/'

  const result = render(
    <I18nProvider initial={options.language ?? 'en'}>
      <FarmContext.Provider value={{ farm, db, sync: stubSync() }}>
        <MemoryRouter initialEntries={[options.at ?? route]}>
          <Routes>
            <Route path={route} element={ui} />
            {options.extraRoutes}
          </Routes>
        </MemoryRouter>
      </FarmContext.Provider>
    </I18nProvider>,
  )

  return { ...result, db, farm }
}

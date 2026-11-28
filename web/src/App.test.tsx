import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { App } from './App'
import type { AuthApi } from './api/authApi'
import { AuthProvider, type Services } from './auth/AuthContext'
import type { Session } from './auth/session'
import { getFarmDb } from './db/db'
import { I18nProvider } from './i18n'
import type { Role } from './lib/permissions'
import { FakeServer } from './test/fakeServer'
import type { ApiResult, SyncApi } from './sync/types'

let counter = 0

/**
 * The whole app, with the real database and the real sync engine, talking to an
 * in-memory server through a "network" the test can switch off and on.
 */
function launch(options: { role?: Role; path?: string; server?: FakeServer; online?: boolean } = {}) {
  counter += 1
  const server = options.server ?? new FakeServer()
  const net = { online: options.online ?? true, expired: false }
  const role = options.role ?? 'owner'

  const farm = { id: `app-farm-${counter}`, name: 'Ruto Dairy', location: 'Cheboin', role }
  const user = { id: 'u-1', phone: '+254712345678', name: 'Elias', language: 'en' as const }

  const gate = <T,>(run: () => Promise<ApiResult<T>>): Promise<ApiResult<T>> =>
    net.expired ? Promise.resolve({ ok: false, reason: 'unauthorized' }) : net.online ? run() : Promise.resolve({ ok: false, reason: 'offline' })

  const sync: SyncApi = {
    push: (farmId, mutations) => gate(() => server.push(farmId, mutations)),
    pull: (farmId, cursor, limit) => gate(() => server.pull(farmId, cursor, limit)),
  }

  const auth = {
    me: vi.fn(async () => ({ ok: true as const, data: { user, farms: [farm] } })),
    logout: vi.fn(async () => ({ ok: true as const, data: undefined })),
    updateProfile: vi.fn(async () => ({ ok: true as const, data: { user } })),
    requestOtp: vi.fn(),
    verifyOtp: vi.fn(),
    createFarm: vi.fn(),
  } as unknown as AuthApi

  const services: Services = { auth, sync }
  const session: Session = { token: 'tok', user, farms: [farm], farmId: farm.id }

  render(
    <I18nProvider initial="en">
      <AuthProvider services={services} initialSession={session}>
        <MemoryRouter initialEntries={[options.path ?? '/']}>
          <App />
        </MemoryRouter>
      </AuthProvider>
    </I18nProvider>,
  )

  return { server, net, farm, db: getFarmDb(farm.id), user: userEvent.setup() }
}

const comeOnline = (net: { online: boolean }) => {
  net.online = true
  window.dispatchEvent(new Event('online'))
}

afterEach(() => localStorage.clear())

describe('working offline', () => {
  it('milk recorded with no connection is kept, then reaches the server when the connection returns', async () => {
    const { server, net, user } = launch({ path: '/milk', online: false })

    await user.type(await screen.findByLabelText('Litres'), '12.5')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    // Saved on the phone at once, and shown, with no network at all.
    expect(await screen.findByRole('status')).toHaveTextContent('Saved: 12.5 L')
    expect(await screen.findByTestId('day-total')).toHaveTextContent('Total: 12.5 L')

    // The badge is honest that it has not reached the server yet.
    expect(await screen.findByText(/Offline · 1 waiting/, {}, { timeout: 4000 })).toBeInTheDocument()
    expect(server.live('milk_records')).toHaveLength(0)

    comeOnline(net)

    expect(await screen.findByText(/Saved/, { selector: '.badge' }, { timeout: 4000 })).toBeInTheDocument()
    expect(server.live('milk_records')).toHaveLength(1)
    expect(server.live('milk_records')[0]!.record).toMatchObject({ litres: '12.5', session: expect.any(String) })
  }, 15_000)

  it('everything done while offline arrives together, in order', async () => {
    const { server, net, user } = launch({ path: '/herd/new', online: false })

    await user.type(await screen.findByLabelText('Tag or number'), 'A001')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByText('A001')

    await user.click(within(screen.getByRole('navigation', { name: 'Main' })).getByRole('link', { name: /Milk/ }))
    await user.click(await screen.findByLabelText('One cow'))
    await user.selectOptions(await screen.findByLabelText('Cow'), await screen.findByRole('option', { name: 'A001' }))
    await user.type(screen.getByLabelText('Litres'), '9')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByRole('status')

    comeOnline(net)

    await waitFor(() => expect(server.live('milk_records')).toHaveLength(1), { timeout: 4000 })
    const cow = server.live('animals')[0]!
    expect(cow.record).toMatchObject({ tag: 'A001' })
    expect(server.live('milk_records')[0]!.record).toMatchObject({ animal_id: cow.record.id, litres: '9' })
    // The cow was sent before the milk that refers to her.
    expect(cow.cursor).toBeLessThan(server.live('milk_records')[0]!.cursor)
  }, 20_000)

  it('shows what is already on the server when the app opens', async () => {
    const server = new FakeServer()
    server.external('animals', { id: 'a-1', tag: 'B007', name: 'Mama', status: 'active', breed: null, date_of_birth: null, dam_id: null })

    launch({ path: '/herd', server })

    expect(await screen.findByText('B007', {}, { timeout: 4000 })).toBeInTheDocument()
  })
})

describe('what the screen says about syncing', () => {
  it('asks the person to sign in again when the session has expired', async () => {
    const { net } = launch()
    net.expired = true
    window.dispatchEvent(new Event('online'))

    const link = await screen.findByRole('link', { name: 'Sign in again' }, { timeout: 4000 })
    expect(link).toHaveAttribute('href', '/login')
  })

  it('shows a change the server refused, and lets the person remove it', async () => {
    const { server, net, db, user } = launch({ path: '/milk', online: false })

    await user.type(await screen.findByLabelText('Litres'), '13')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByRole('status')

    const [record] = await db.milk_records.toArray()
    server.rejectIds.add(record!.id)
    comeOnline(net)

    await user.click(screen.getByRole('link', { name: /Settings/ }))

    const heading = await screen.findByRole('heading', { name: 'Not saved' }, { timeout: 4000 })
    const section = heading.closest('section')!
    expect(within(section).getByText('Milk record')).toBeInTheDocument()
    expect(within(section).getByText(/Not valid/)).toBeInTheDocument()

    await user.click(within(section).getByRole('button', { name: 'Remove' }))

    await waitFor(async () => expect(await db.milk_records.count()).toBe(0))
await waitFor(() =>
  expect(screen.queryByRole('heading', { name: 'Not saved' })).not.toBeInTheDocument()
)
  }, 20_000)
})

describe('each role sees only its own parts', () => {
  const tabs = async () => {
    const nav = await screen.findByRole('navigation', { name: 'Main' })
    return within(nav)
      .getAllByRole('link')
      .map((link) => link.textContent!.replace(/[^\p{L}]/gu, ''))
  }

  it('an owner sees milk and cows', async () => {
    launch({ role: 'owner' })
    expect(await tabs()).toEqual(['Home', 'Milk', 'Cows', 'Settings'])
  })

  it('a worker sees milk and cows', async () => {
    launch({ role: 'worker' })
    expect(await tabs()).toEqual(['Home', 'Milk', 'Cows', 'Settings'])
  })

  it('a vet sees cows but not milk', async () => {
    launch({ role: 'vet' })
    expect(await tabs()).toEqual(['Home', 'Cows', 'Settings'])
  })

  it('a co-op officer sees milk but not cows', async () => {
    launch({ role: 'coop_officer' })
    expect(await tabs()).toEqual(['Home', 'Milk', 'Settings'])
  })

  it('a page typed into the address bar is still protected', async () => {
    launch({ role: 'vet', path: '/milk' })
    expect(await screen.findByText('You do not have access to this page.')).toBeInTheDocument()
    expect(screen.queryByLabelText('Litres')).not.toBeInTheDocument()
  })
})

describe('the home screen', () => {
  it('greets the person and totals today\'s milk', async () => {
    const { user } = launch({ path: '/milk' })

    await user.type(await screen.findByLabelText('Litres'), '12.5')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByRole('status')

    await user.click(screen.getByRole('link', { name: /Home/ }))

    expect(await screen.findByRole('heading', { name: 'Hello, Elias' })).toBeInTheDocument()
    expect(await screen.findByTestId('today-total')).toHaveTextContent('12.5 L')
  })

  it('lists reminders that are due, with the cow', async () => {
    const server = new FakeServer()
    const today = new Date(Date.now() + 3 * 3600 * 1000).toISOString().slice(0, 10)
    server.external('animals', { id: 'a-1', tag: 'A001', name: 'Chepkoech', status: 'active', breed: null, date_of_birth: null, dam_id: null })
    server.external('reminders', { id: 'r-1', animal_id: 'a-1', kind: 'pregnancy_check', due_on: today, status: 'pending' })
    server.external('reminders', { id: 'r-2', animal_id: 'a-1', kind: 'dry_off', due_on: today, status: 'done' })

    launch({ server })

    expect(await screen.findByText('Pregnancy check', {}, { timeout: 4000 })).toBeInTheDocument()
    expect(screen.getByText('due today')).toBeInTheDocument()
    expect(screen.queryByText('Dry off')).not.toBeInTheDocument() // already done
  })
})

import { cleanup, render, screen, waitFor, within } from '@testing-library/react'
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

  const farm = { id: `app-farm-${counter}`, name: 'Ruto Dairy', location: 'Dairnexa', role }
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
    <I18nProvider>
      <AuthProvider services={services} initialSession={session}>
        <MemoryRouter initialEntries={[options.path ?? '/']}>
          <App />
        </MemoryRouter>
      </AuthProvider>
    </I18nProvider>,
  )

  return { server, net, farm, db: getFarmDb(farm.id), user: userEvent.setup() }
}

function launchWithUnmount(options: Parameters<typeof launch>[0]) {
  const view = launch(options)
  return { ...view, unmount: () => cleanup() }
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
    await waitFor(() => expect(screen.getByTestId('day-total')).toHaveTextContent('Total: 12.5 L'))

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
    await waitFor(() => expect(screen.getByText('A001')).toBeInTheDocument())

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
    // The screen catches up a moment after the database does.
    await waitFor(() => expect(screen.queryByRole('heading', { name: 'Not saved' })).not.toBeInTheDocument())
  }, 20_000)
})

describe('each role sees only its own parts', () => {
  const tabs = async () => {
    const nav = await screen.findByRole('navigation', { name: 'Main' })
    return within(nav)
      .getAllByRole('link')
      .map((link) => link.textContent!.replace(/[^\p{L}]/gu, ''))
  }

  it('an owner sees milk, cows, breeding and money', async () => {
    launch({ role: 'owner' })
    expect(await tabs()).toEqual(['Home', 'Milk', 'Cows', 'Money', 'Breeding', 'Settings'])
  })

  it('a worker sees milk, cows and breeding but never the money', async () => {
    launch({ role: 'worker' })
    expect(await tabs()).toEqual(['Home', 'Milk', 'Cows', 'Breeding', 'Settings'])
  })

  it('a vet sees cows and breeding but not milk', async () => {
    launch({ role: 'vet' })
    expect(await tabs()).toEqual(['Home', 'Cows', 'Breeding', 'Settings'])
  })

  it('a co-op officer sees milk but not cows', async () => {
    launch({ role: 'coop_officer' })
    expect(await tabs()).toEqual(['Home', 'Milk', 'Settings'])
  })

  it('money pages typed into the address bar are protected too', async () => {
    for (const path of ['/money', '/money/sales', '/money/sales/new', '/money/expenses/new']) {
      const { unmount } = launchWithUnmount({ role: 'worker', path })
      expect(await screen.findByText('You do not have access to this page.')).toBeInTheDocument()
      unmount()
    }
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
    await waitFor(() => expect(screen.getByTestId('today-total')).toHaveTextContent('12.5 L'))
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

describe('money, offline', () => {
  it('a sale and its payment recorded before any sync both reach the server, and the phone still agrees afterwards', async () => {
    const { server, net, db, user } = launch({ path: '/money/sales/new', online: false })

    await user.type(await screen.findByLabelText('Litres sold'), '100')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await user.click(await screen.findByRole('link', { name: /KES 4,500/ }))
    await user.type(await screen.findByLabelText('Amount received (KES)'), '1000')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))
    await waitFor(() => expect(screen.getByTestId('sale-paid')).toHaveTextContent('KES 1,000'))

    // Two queued changes, in this order: the sale must reach the server before its payment.
    expect((await db.outbox.orderBy('seq').toArray()).map((item) => item.table)).toEqual(['milk_sales', 'sale_payments'])
    expect(server.live('milk_sales')).toHaveLength(0)

    comeOnline(net)

    await waitFor(() => expect(server.live('milk_sales')).toHaveLength(1), { timeout: 4000 })
    expect(server.live('milk_sales')[0]!.record).toMatchObject({ amount_cents: 450_000, paid_cents: 100_000 })
    expect(server.live('sale_payments')).toHaveLength(1)

    // The server's copy comes back down; it must not overwrite the payment with "unpaid".
    await screen.findByText(/Saved/, { selector: '.badge' }, { timeout: 4000 })
    expect((await db.milk_sales.toArray())[0]).toMatchObject({ paid_cents: 100_000, amount_cents: 450_000 })
    expect(screen.getByTestId('sale-paid')).toHaveTextContent('KES 1,000')
    expect(screen.getByTestId('sale-status')).toHaveTextContent('Part paid')
  }, 20_000)

  it('a new buyer reaches the server before the sale that names them', async () => {
    const { server, net, user } = launch({ path: '/money/sales/new', online: false })

    await user.click(await screen.findByRole('button', { name: '+ New buyer' }))
    await user.type(screen.getByLabelText('Name of the buyer'), 'Mama Mboga')
    await user.type(screen.getByLabelText('Litres sold'), '10')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByText(/KES 450/)

    comeOnline(net)

    await waitFor(() => expect(server.live('milk_sales')).toHaveLength(1), { timeout: 4000 })
    const buyer = server.live('buyers')[0]!
    const sale = server.live('milk_sales')[0]!
    expect(buyer.record).toMatchObject({ name: 'Mama Mboga' })
    expect(sale.record.buyer_id).toBe(buyer.record.id)
    expect(buyer.cursor).toBeLessThan(sale.cursor)
  }, 20_000)

  it('a feed purchase made offline arrives with what was bought', async () => {
    const { server, net, user } = launch({ path: '/money/expenses/new', online: false })

    await user.type(await screen.findByLabelText('Amount (KES)'), '1500')
    await user.type(screen.getByLabelText(/What did you buy/), 'Dairy meal')
    await user.type(screen.getByLabelText(/How much/), '50')
    await user.selectOptions(screen.getByLabelText('Unit'), 'bag')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByTestId('expenses-total')

    comeOnline(net)

    await waitFor(() => expect(server.live('expenses')).toHaveLength(1), { timeout: 4000 })
    expect(server.live('expenses')[0]!.record).toMatchObject({
      category: 'feed',
      amount_cents: 150_000,
      item: 'Dairy meal',
      quantity: '50',
      unit: 'bag',
    })
  }, 20_000)

  it('a sale the server refuses is shown in Settings, with the money intact on the phone', async () => {
    const { server, net, db, user } = launch({ path: '/money/sales/new', online: false })

    await user.type(await screen.findByLabelText('Litres sold'), '100')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByTestId('sales-total')

    const [record] = await db.milk_sales.toArray()
    server.rejectIds.add(record!.id)
    comeOnline(net)

    await user.click(screen.getByRole('link', { name: /Settings/ }))
    const heading = await screen.findByRole('heading', { name: 'Not saved' }, { timeout: 4000 })

    expect(within(heading.closest('section')!).getByText('Milk sale')).toBeInTheDocument()
    expect(await db.milk_sales.count()).toBe(1) // still the farmer's record until they decide
  }, 20_000)

  it('the monthly summary builds itself from data that arrived from the server', async () => {
    const server = new FakeServer()
    const month = new Date(Date.now() + 3 * 3600 * 1000).toISOString().slice(0, 7)
    server.external('milk_sales', { id: 's-1', buyer_id: null, sold_on: `${month}-02`, litres: '100.00', price_cents: 4500, amount_cents: 450_000, paid_cents: 450_000, notes: null })
    server.external('expenses', { id: 'e-1', category: 'feed', spent_on: `${month}-03`, amount_cents: 150_000, description: null, item: null, quantity: null, unit: null })
    server.external('milk_records', { id: 'm-1', animal_id: null, recorded_on: `${month}-02`, session: 'morning', litres: '60.00', notes: null })

    launch({ server, path: '/money' })

    await waitFor(() => expect(screen.getByTestId('profit')).toHaveTextContent('KES 3,000'), { timeout: 4000 })
    expect(screen.getByTestId('feed-per-litre')).toHaveTextContent('KES 25') // KES 1,500 over 60 L
  })
})

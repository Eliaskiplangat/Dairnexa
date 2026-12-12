import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { Route } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import type { Buyer, MilkSale } from '../db/records'
import { currentMonth, shiftMonth } from '../lib/months'
import { renderInFarm } from '../test/utils'
import { SaleDetail } from './SaleDetail'
import { SaleForm } from './SaleForm'
import { Sales } from './Sales'

const thisMonth = currentMonth()
const day = (month: string, n: number) => `${month}-${String(n).padStart(2, '0')}`

const sale = (overrides: Partial<MilkSale> = {}): MilkSale => ({
  id: 's-1',
  buyer_id: null,
  sold_on: day(thisMonth, 1),
  litres: '100',
  price_cents: 4500,
  amount_cents: 450_000,
  paid_cents: 0,
  notes: null,
  ...overrides,
})

const buyer = (overrides: Partial<Buyer> = {}): Buyer => ({ id: 'b-1', name: 'Dairnexa Co-op', kind: 'cooperative', phone: null, ...overrides })

afterEach(() => {
  vi.restoreAllMocks()
  localStorage.clear()
})

describe('recording a sale', () => {
  const list = <Route path="/money/sales" element={<div>SALES LIST</div>} />
  const open = () => renderInFarm(<SaleForm />, { route: '/money/sales/new', extraRoutes: list })

  it('shows the total as the farmer types', async () => {
    const user = userEvent.setup()
    open()

    expect(screen.queryByTestId('sale-total')).not.toBeInTheDocument()
    await user.type(screen.getByLabelText('Litres sold'), '100')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')

    expect(screen.getByTestId('sale-total')).toHaveTextContent('Total: KES 4,500')
  })

  it('saves the sale with the amount worked out, and queues it', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.type(screen.getByLabelText('Litres sold'), '12.5')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45.50')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    expect(await screen.findByText('SALES LIST')).toBeInTheDocument()

    const [saved] = await db.milk_sales.toArray()
    expect(saved).toMatchObject({ litres: '12.5', price_cents: 4550, amount_cents: 56_875, paid_cents: 0, buyer_id: null })
    expect((await db.outbox.toArray())[0]).toMatchObject({ table: 'milk_sales', kind: 'create', op: 'upsert' })
  })

  it('records money already received', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.type(screen.getByLabelText('Litres sold'), '100')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.type(screen.getByLabelText(/Money received now/), '1,000')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByText('SALES LIST')
    expect((await db.milk_sales.toArray())[0]).toMatchObject({ amount_cents: 450_000, paid_cents: 100_000 })
  })

  it('refuses more money received than the total', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.type(screen.getByLabelText('Litres sold'), '100')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.type(screen.getByLabelText(/Money received now/), '4501')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('The money received cannot be more than the total.'))
    expect(await db.milk_sales.count()).toBe(0)
  })

  it.each([
    ['litres', '', '45', 'Enter litres between 0.01 and 99,999.'],
    ['litres', 'abc', '45', 'Enter litres between 0.01 and 99,999.'],
    ['litres', '0', '45', 'Enter litres between 0.01 and 99,999.'],
    ['litres', '100000', '45', 'Enter litres between 0.01 and 99,999.'],
    ['price', '100', '', 'Enter the price per litre'],
    ['price', '100', '0', 'Enter the price per litre'],
    ['price', '100', 'abc', 'Enter the price per litre'],
    ['price', '100', '10001', 'Enter the price per litre'],
  ])('refuses a bad %s (%j, %j) and saves nothing', async (_field, litres, price, message) => {
    const user = userEvent.setup()
    const { db } = open()

    if (litres) await user.type(screen.getByLabelText('Litres sold'), litres)
    if (price) await user.type(screen.getByLabelText('Price per litre (KES)'), price)
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent(message))
    expect(await db.milk_sales.count()).toBe(0)
    expect(await db.outbox.count()).toBe(0)
  })

  it('accepts a whole day\'s milk, far more than one milk record allows', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.type(screen.getByLabelText('Litres sold'), '1250')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByText('SALES LIST')
    expect((await db.milk_sales.toArray())[0]).toMatchObject({ litres: '1250', amount_cents: 5_625_000 })
  })

  it('uses an existing buyer', async () => {
    const user = userEvent.setup()
    const { db } = open()
    await db.buyers.put(buyer())

    await user.selectOptions(await screen.findByLabelText('Buyer'), await screen.findByRole('option', { name: 'Dairnexa Co-op' }))
    await user.type(screen.getByLabelText('Litres sold'), '10')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByText('SALES LIST')
    expect((await db.milk_sales.toArray())[0]!.buyer_id).toBe('b-1')
  })

  it('creates a new buyer first, so the server meets the buyer before the sale', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.click(screen.getByRole('button', { name: '+ New buyer' }))
    await user.type(screen.getByLabelText('Name of the buyer'), 'Mama Mboga')
    await user.click(screen.getByLabelText('Household'))
    await user.type(screen.getByLabelText('Litres sold'), '10')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByText('SALES LIST')
    const [newBuyer] = await db.buyers.toArray()
    expect(newBuyer).toMatchObject({ name: 'Mama Mboga', kind: 'household' })
    expect((await db.milk_sales.toArray())[0]!.buyer_id).toBe(newBuyer!.id)
    expect((await db.outbox.orderBy('seq').toArray()).map((item) => item.table)).toEqual(['buyers', 'milk_sales'])
  })

  it('needs a name for a new buyer', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.click(screen.getByRole('button', { name: '+ New buyer' }))
    await user.type(screen.getByLabelText('Litres sold'), '10')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '45')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Please enter the name of the buyer.'))
    expect(await db.milk_sales.count()).toBe(0)
    expect(await db.buyers.count()).toBe(0)
  })

  it('remembers the price for next time', async () => {
    const user = userEvent.setup()
    const { farm } = open()

    await user.type(screen.getByLabelText('Litres sold'), '10')
    await user.type(screen.getByLabelText('Price per litre (KES)'), '47')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByText('SALES LIST')
    expect(localStorage.getItem(`dairnexa.lastPrice.${farm.id}`)).toBe('47')
  })

  it('starts with the price used last time', async () => {
    localStorage.setItem('dairnexa.lastPrice.remembered-farm', '46')
    renderInFarm(<SaleForm />, { route: '/money/sales/new', farmId: 'remembered-farm' })

    expect(screen.getByLabelText('Price per litre (KES)')).toHaveValue('46')
  })
})

describe('the sales list', () => {
  it('shows this month\'s sales, newest first, with buyer and payment status', async () => {
    const { db } = renderInFarm(<Sales />, { route: '/money/sales' })
    await db.buyers.put(buyer())
    await db.milk_sales.bulkPut([
      sale({ id: 's-1', sold_on: day(thisMonth, 1), buyer_id: 'b-1' }),
      sale({ id: 's-2', sold_on: day(thisMonth, 2), amount_cents: 225_000, litres: '50', paid_cents: 225_000 }),
      sale({ id: 's-3', sold_on: day(thisMonth, 3), amount_cents: 100_000, paid_cents: 40_000 }),
    ])

    const rows = await screen.findAllByRole('link', { name: /KES/ })
    expect(rows).toHaveLength(3)
    expect(rows[0]).toHaveTextContent('KES 1,000') // newest first (the 3rd)
    expect(rows[0]).toHaveTextContent('Part paid')
    expect(rows[1]).toHaveTextContent('KES 2,250')
    expect(rows[1]).toHaveTextContent('Paid')
    expect(rows[2]).toHaveTextContent('KES 4,500')
    expect(rows[2]).toHaveTextContent('Dairnexa Co-op')
    expect(rows[2]).toHaveTextContent('Not paid')

    expect(screen.getByTestId('sales-total')).toHaveTextContent('Sales this month: KES 7,750')
  })

  it('shows only the chosen month, and can move between months', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Sales />, { route: '/money/sales' })
    const lastMonth = shiftMonth(thisMonth, -1)
    await db.milk_sales.bulkPut([
      sale({ id: 's-now', sold_on: day(thisMonth, 1) }),
      sale({ id: 's-old', sold_on: day(lastMonth, 15), amount_cents: 99_900 }),
    ])

    await waitFor(() => expect(screen.getByTestId('sales-total')).toHaveTextContent('KES 4,500'))

    await user.click(screen.getByRole('button', { name: 'Previous month' }))
    await waitFor(() => expect(screen.getByTestId('sales-total')).toHaveTextContent('KES 999'))
  })

  it('cannot go past the current month', async () => {
    renderInFarm(<Sales />, { route: '/money/sales' })
    expect(await screen.findByRole('button', { name: 'Next month' })).toBeDisabled()
  })

  it('says so when there are none', async () => {
    renderInFarm(<Sales />, { route: '/money/sales' })
    expect(await screen.findByText('No sales this month.')).toBeInTheDocument()
  })
})

describe('one sale', () => {
  async function open(overrides: Partial<MilkSale> = {}, role: 'owner' | 'worker' = 'owner') {
    const user = userEvent.setup()
    const view = renderInFarm(<SaleDetail />, {
      route: '/money/sales/:id',
      at: '/money/sales/s-1',
      role,
      extraRoutes: <Route path="/money/sales" element={<div>SALES LIST</div>} />,
    })
    await view.db.buyers.put(buyer())
    await view.db.milk_sales.put(sale({ buyer_id: 'b-1', ...overrides }))
    return { user, ...view }
  }

  it('shows what was sold, what was paid and what is owed', async () => {
    await open({ paid_cents: 100_000 })

    await waitFor(() => expect(screen.getByTestId('sale-amount')).toHaveTextContent('KES 4,500'))
    expect(screen.getByTestId('sale-paid')).toHaveTextContent('KES 1,000')
    expect(screen.getByTestId('sale-balance')).toHaveTextContent('KES 3,500')
    expect(screen.getByTestId('sale-status')).toHaveTextContent('Part paid')
    expect(await screen.findByText(/Dairnexa Co-op/)).toBeInTheDocument()
    expect(screen.getByText(/100 L at KES 45 per litre/)).toBeInTheDocument()
  })

  it('records a part payment and queues it as its own payment', async () => {
    const { user, db } = await open()

    await user.type(await screen.findByLabelText('Amount received (KES)'), '1000')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))

    await waitFor(() => expect(screen.getByTestId('sale-paid')).toHaveTextContent('KES 1,000'))
    expect(screen.getByTestId('sale-status')).toHaveTextContent('Part paid')
    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(100_000)
    // Only the payment is queued, never a new total for the sale: sending both would count it twice.
    const queued = await db.outbox.toArray()
    expect(queued).toHaveLength(1)
    expect(queued[0]).toMatchObject({
      table: 'sale_payments',
      kind: 'create',
      op: 'upsert',
      data: expect.objectContaining({ sale_id: 's-1', amount_cents: 100_000, source: 'manual' }),
    })
    expect(queued[0]!.data).not.toHaveProperty('paid_cents')
  })

  it('adds a second payment to the first', async () => {
    const { user } = await open({ paid_cents: 100_000 })

    await user.type(await screen.findByLabelText('Amount received (KES)'), '500')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))

    await waitFor(() => expect(screen.getByTestId('sale-paid')).toHaveTextContent('KES 1,500'))
  })

  it('will not take more than is still owed', async () => {
    const { user, db } = await open({ paid_cents: 100_000 })

    await user.type(await screen.findByLabelText('Amount received (KES)'), '3501')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('That is more than is still owed (KES 3,500).'))
    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(100_000)
  })

  it.each(['', '0', 'abc', '-5'])('refuses the payment %j', async (value) => {
    const { user, db } = await open()

    if (value) await user.type(await screen.findByLabelText('Amount received (KES)'), value)
    await user.click(await screen.findByRole('button', { name: 'Save payment' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Enter an amount'))
    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(0)
  })

  it('marks the whole sale as paid in one tap', async () => {
    const { user, db } = await open({ paid_cents: 100_000 })

    await user.click(await screen.findByRole('button', { name: 'Mark as fully paid' }))

    await waitFor(() => expect(screen.getByTestId('sale-status')).toHaveTextContent('Paid'))
    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(450_000)
    expect(screen.queryByLabelText('Amount received (KES)')).not.toBeInTheDocument()
  })

  it('queues the remaining balance as one payment when marked paid', async () => {
    const { user, db } = await open({ paid_cents: 100_000 })

    await user.click(await screen.findByRole('button', { name: 'Mark as fully paid' }))

    await waitFor(() => expect(screen.getByTestId('sale-status')).toHaveTextContent('Paid'))
    const queued = await db.outbox.toArray()
    expect(queued).toHaveLength(1)
    expect(queued[0]).toMatchObject({ table: 'sale_payments', data: expect.objectContaining({ amount_cents: 350_000 }) })
  })

  it('records the M-Pesa code with the payment', async () => {
    const { user, db } = await open()

    await user.type(await screen.findByLabelText('Amount received (KES)'), '1000')
    await user.type(screen.getByLabelText(/M-Pesa code/), 'qgh7xyz123')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))

    await waitFor(() => expect(screen.getByTestId('sale-paid')).toHaveTextContent('KES 1,000'))
    const [saved] = await db.sale_payments.toArray()
    expect(saved).toMatchObject({ receipt: 'QGH7XYZ123', source: 'mpesa_reported', amount_cents: 100_000 })
  })

  it('refuses a code that is not an M-Pesa code, and saves nothing', async () => {
    const { user, db } = await open()

    await user.type(await screen.findByLabelText('Amount received (KES)'), '1000')
    await user.type(screen.getByLabelText(/M-Pesa code/), 'abc')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('An M-Pesa code has 8 to 12 letters and numbers'))
    expect(await db.sale_payments.count()).toBe(0)
    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(0)
  })

  it('refuses a code already recorded on this phone', async () => {
    const { user, db } = await open()

    await user.type(await screen.findByLabelText('Amount received (KES)'), '500')
    await user.type(screen.getByLabelText(/M-Pesa code/), 'QGH7XYZ123')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))
    await waitFor(() => expect(screen.getByTestId('sale-paid')).toHaveTextContent('KES 500'))

    await user.type(screen.getByLabelText('Amount received (KES)'), '500')
    await user.type(screen.getByLabelText(/M-Pesa code/), 'qgh7xyz123')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('That M-Pesa code is already recorded.'))
    expect(await db.sale_payments.count()).toBe(1)
    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(50_000)
  })

  it('lists the payments, newest first, saying how each was recorded', async () => {
    const { db } = await open({ paid_cents: 150_000 })
    await db.sale_payments.bulkPut([
      { id: 'p-1', sale_id: 's-1', amount_cents: 100_000, paid_on: '2026-12-02', source: 'manual' },
      { id: 'p-2', sale_id: 's-1', amount_cents: 50_000, paid_on: '2026-12-03', source: 'mpesa_reported', receipt: 'QGH7XYZ123' },
    ])

    const list = await screen.findByRole('list', { name: 'Payments received' })
    const rows = within(list).getAllByRole('listitem')

    expect(rows).toHaveLength(2)
    expect(rows[0]).toHaveTextContent('KES 500')
    expect(rows[0]).toHaveTextContent('M-Pesa code QGH7XYZ123 (typed in)')
    expect(rows[0]).not.toHaveTextContent('confirmed')
    expect(rows[1]).toHaveTextContent('KES 1,000')
    expect(rows[1]).toHaveTextContent('Recorded by hand')
  })

  it('shows a payment as it is recorded', async () => {
    const { user } = await open()

    await user.type(await screen.findByLabelText('Amount received (KES)'), '1000')
    await user.click(screen.getByRole('button', { name: 'Save payment' }))

    const list = await screen.findByRole('list', { name: 'Payments received' })
    expect(within(list).getAllByRole('listitem')).toHaveLength(1)
  })

  it('shows no payments list when none are recorded', async () => {
    await open()
    await screen.findByTestId('sale-amount')
    expect(screen.queryByRole('list', { name: 'Payments received' })).not.toBeInTheDocument()
  })

  it('offers no payment form once everything is paid', async () => {
    await open({ paid_cents: 450_000 })
    await screen.findByTestId('sale-status')
    expect(screen.queryByLabelText('Amount received (KES)')).not.toBeInTheDocument()
  })

  it('deletes the sale after confirming, and says how to correct a mistake', async () => {
    const { user, db } = await open()
    vi.spyOn(window, 'confirm').mockReturnValue(true)

    expect(await screen.findByText('To correct a mistake, delete the sale and record it again.')).toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: 'Delete' }))

    expect(await screen.findByText('SALES LIST')).toBeInTheDocument()
    expect(await db.milk_sales.count()).toBe(0)
    expect((await db.outbox.toArray())[0]).toMatchObject({ op: 'delete', id: 's-1' })
  })

  it('keeps the sale when the owner says no', async () => {
    const { user, db } = await open()
    vi.spyOn(window, 'confirm').mockReturnValue(false)

    await user.click(await screen.findByRole('button', { name: 'Delete' }))

    await waitFor(() => expect(window.confirm).toHaveBeenCalled())
    expect(await db.milk_sales.count()).toBe(1)
  })

  it('shows a worker the sale but no way to change it', async () => {
    await open({}, 'worker')

    expect(await screen.findByTestId('sale-amount')).toBeInTheDocument()
    expect(screen.queryByLabelText('Amount received (KES)')).not.toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Delete' })).not.toBeInTheDocument()
  })

  it('says so when the sale does not exist', async () => {
    renderInFarm(<SaleDetail />, { route: '/money/sales/:id', at: '/money/sales/nope' })
    expect(await within(document.body).findByText('This sale was not found.')).toBeInTheDocument()
  })
})

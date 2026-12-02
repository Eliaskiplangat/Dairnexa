import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it } from 'vitest'
import type { FarmDB } from '../db/db'
import { currentMonth, shiftMonth } from '../lib/months'
import { renderInFarm } from '../test/utils'
import { Money } from './Money'

const month = currentMonth()
const day = (m: string, n: number) => `${m}-${String(n).padStart(2, '0')}`

/** The same month the server's own report test uses, so the two must agree. */
async function seedServerExampleMonth(db: FarmDB, paid = 0) {
  const m = month
  await db.milk_records.bulkPut([
    { id: 'm1', animal_id: null, recorded_on: day(m, 10), session: 'morning', litres: '60.00', notes: null },
    { id: 'm2', animal_id: null, recorded_on: day(m, 10), session: 'evening', litres: '40.00', notes: null },
    { id: 'm3', animal_id: null, recorded_on: day(m, 11), session: 'midday', litres: '50.00', notes: null },
  ])
  await db.milk_sales.put({ id: 's1', buyer_id: null, sold_on: day(m, 12), litres: '100.00', price_cents: 4500, amount_cents: 450_000, paid_cents: paid, notes: null })
  await db.expenses.bulkPut([
    { id: 'e1', category: 'feed', spent_on: day(m, 5), amount_cents: 150_000, description: null, item: null, quantity: null, unit: null },
    { id: 'e2', category: 'vet', spent_on: day(m, 6), amount_cents: 50_000, description: null, item: null, quantity: null, unit: null },
  ])
}

describe('the monthly summary', () => {
  it('gives the same answers as the server for the same month', async () => {
    const { db } = renderInFarm(<Money />, { route: '/money' })
    await seedServerExampleMonth(db)

    await waitFor(() => expect(screen.getByTestId('profit')).toHaveTextContent('KES 2,500'))
    expect(screen.getByTestId('income')).toHaveTextContent('KES 4,500')
    expect(screen.getByTestId('expenses')).toHaveTextContent('KES 2,000')
    expect(screen.getByTestId('produced')).toHaveTextContent('150 L')
    expect(screen.getByTestId('sold')).toHaveTextContent('100 L')
    expect(screen.getByTestId('feed')).toHaveTextContent('KES 1,500')
    expect(screen.getByTestId('feed-per-litre')).toHaveTextContent('KES 10')
    expect(screen.getByRole('heading', { name: 'Profit' })).toBeInTheDocument()
  })

  it('shows what buyers still owe', async () => {
    const { db } = renderInFarm(<Money />, { route: '/money' })
    await seedServerExampleMonth(db, 100_000)

    await waitFor(() => expect(screen.getByTestId('owed')).toHaveTextContent('KES 3,500'))
  })

  it('does not show the owed card when nothing is owed', async () => {
    const { db } = renderInFarm(<Money />, { route: '/money' })
    await seedServerExampleMonth(db, 450_000)

    // Wait until the month's figures have arrived, then check the card is absent.
    await waitFor(() => expect(screen.getByTestId('income')).toHaveTextContent('KES 4,500'))
    expect(screen.queryByTestId('owed')).not.toBeInTheDocument()
  })

  it('breaks spending down by type', async () => {
    const { db } = renderInFarm(<Money />, { route: '/money' })
    await seedServerExampleMonth(db)

    await screen.findByTestId('profit')
    expect(screen.getByText('KES 500')).toBeInTheDocument()
    expect(screen.getByRole('heading', { name: 'Spending by type' })).toBeInTheDocument()
  })

  it('calls a losing month a loss, in red, with the minus sign', async () => {
    const { db } = renderInFarm(<Money />, { route: '/money' })
    await db.expenses.put({ id: 'e1', category: 'feed', spent_on: day(month, 5), amount_cents: 80_000, description: null, item: null, quantity: null, unit: null })

    await waitFor(() => expect(screen.getByTestId('profit')).toHaveTextContent('-KES 800'))
    expect(screen.getByRole('heading', { name: 'Loss' })).toBeInTheDocument()
    expect(screen.getByTestId('profit')).toHaveClass('big-number-loss')
  })

  it('an empty month is zeros, with no made-up cost per litre', async () => {
    renderInFarm(<Money />, { route: '/money' })

    await waitFor(() => expect(screen.getByTestId('profit')).toHaveTextContent('KES 0'))
    expect(screen.getByTestId('produced')).toHaveTextContent('0 L')
    expect(screen.queryByTestId('feed-per-litre')).not.toBeInTheDocument()
  })

  it('looks at other months, and only counts that month', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Money />, { route: '/money' })
    await seedServerExampleMonth(db)
    await db.milk_sales.put({ id: 's-old', buyer_id: null, sold_on: day(shiftMonth(month, -1), 3), litres: '10', price_cents: 5000, amount_cents: 50_000, paid_cents: 50_000, notes: null })

    await waitFor(() => expect(screen.getByTestId('income')).toHaveTextContent('KES 4,500'))

    await user.click(screen.getByRole('button', { name: 'Previous month' }))

    await waitFor(() => expect(screen.getByTestId('income')).toHaveTextContent('KES 500'))
  })

  it('offers to record a sale or an expense to those who may', async () => {
    renderInFarm(<Money />, { route: '/money' })
    expect(await screen.findByRole('link', { name: 'Record a sale' })).toHaveAttribute('href', '/money/sales/new')
    expect(screen.getByRole('link', { name: 'Record an expense' })).toHaveAttribute('href', '/money/expenses/new')
  })

  it('shows a role that may only view no recording buttons', async () => {
    renderInFarm(<Money />, { route: '/money', role: 'worker' })
    await screen.findByTestId('profit')
    expect(screen.queryByRole('link', { name: 'Record a sale' })).not.toBeInTheDocument()
  })
})

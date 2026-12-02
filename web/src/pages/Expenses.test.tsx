import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { Route } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import type { Expense } from '../db/records'
import { currentMonth, shiftMonth } from '../lib/months'
import { renderInFarm } from '../test/utils'
import { ExpenseForm } from './ExpenseForm'
import { Expenses } from './Expenses'

const thisMonth = currentMonth()
const day = (month: string, n: number) => `${month}-${String(n).padStart(2, '0')}`

const expense = (overrides: Partial<Expense> = {}): Expense => ({
  id: 'e-1',
  category: 'vet',
  spent_on: day(thisMonth, 1),
  amount_cents: 50_000,
  description: null,
  item: null,
  quantity: null,
  unit: null,
  ...overrides,
})

afterEach(() => vi.restoreAllMocks())

describe('recording an expense', () => {
  const list = <Route path="/money/expenses" element={<div>EXPENSE LIST</div>} />
  const open = () => renderInFarm(<ExpenseForm />, { route: '/money/expenses/new', extraRoutes: list })

  it('starts on feed, the biggest cost, and asks what was bought', () => {
    open()
    expect(screen.getByLabelText('Feed')).toBeChecked()
    expect(screen.getByLabelText(/What did you buy/)).toBeInTheDocument()
    expect(screen.getByLabelText(/How much/)).toBeInTheDocument()
  })

  it('saves a feed purchase with what was bought, and queues it', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.type(screen.getByLabelText('Amount (KES)'), '1,500.50')
    await user.type(screen.getByLabelText(/What did you buy/), 'Dairy meal')
    await user.type(screen.getByLabelText(/How much/), '50')
    await user.selectOptions(screen.getByLabelText('Unit'), 'bag')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByText('EXPENSE LIST')).toBeInTheDocument())
    expect((await db.expenses.toArray())[0]).toMatchObject({
      category: 'feed',
      amount_cents: 150_050,
      item: 'Dairy meal',
      quantity: '50',
      unit: 'bag',
    })
    expect((await db.outbox.toArray())[0]).toMatchObject({ table: 'expenses', kind: 'create' })
  })

  it('a feed purchase needs no details beyond the amount', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.type(screen.getByLabelText('Amount (KES)'), '800')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByText('EXPENSE LIST')
    expect((await db.expenses.toArray())[0]).toMatchObject({ category: 'feed', item: null, quantity: null, unit: null })
  })

  it('other kinds of expense have no feed questions, and keep a note', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.click(screen.getByLabelText('Vet'))
    expect(screen.queryByLabelText(/What did you buy/)).not.toBeInTheDocument()
    expect(screen.queryByLabelText(/How much/)).not.toBeInTheDocument()

    await user.type(screen.getByLabelText('Amount (KES)'), '500')
    await user.type(screen.getByLabelText(/Note/), 'Deworming')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByText('EXPENSE LIST')
    expect((await db.expenses.toArray())[0]).toMatchObject({ category: 'vet', description: 'Deworming', item: null })
  })

  it('does not carry feed details over after switching away from feed', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.type(screen.getByLabelText(/What did you buy/), 'Dairy meal')
    await user.type(screen.getByLabelText(/How much/), '50')
    await user.click(screen.getByLabelText('Transport'))
    await user.type(screen.getByLabelText('Amount (KES)'), '300')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByText('EXPENSE LIST')
    expect((await db.expenses.toArray())[0]).toMatchObject({ category: 'transport', item: null, quantity: null, unit: null })
  })

  it.each(['', '0', 'abc', '-5', '10000001'])('refuses the amount %j and saves nothing', async (value) => {
    const user = userEvent.setup()
    const { db } = open()

    if (value) await user.type(screen.getByLabelText('Amount (KES)'), value)
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Enter the amount'))
    expect(await db.expenses.count()).toBe(0)
    expect(await db.outbox.count()).toBe(0)
  })

  it('refuses a quantity that is not a number', async () => {
    const user = userEvent.setup()
    const { db } = open()

    await user.type(screen.getByLabelText('Amount (KES)'), '1500')
    await user.type(screen.getByLabelText(/How much/), 'lots')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Enter a quantity'))
    expect(await db.expenses.count()).toBe(0)
  })
})

describe('the expense list', () => {
  it('shows this month\'s spending with totals by type, and what each feed purchase was', async () => {
    const { db } = renderInFarm(<Expenses />, { route: '/money/expenses' })
    await db.expenses.bulkPut([
      expense({ id: 'e-1', category: 'feed', amount_cents: 100_000, item: 'Dairy meal', quantity: '50.00', unit: 'bag' }),
      expense({ id: 'e-2', category: 'feed', amount_cents: 20_000 }),
      expense({ id: 'e-3', category: 'vet', amount_cents: 50_000, description: 'Deworming', spent_on: day(thisMonth, 2) }),
    ])

    await waitFor(() => expect(screen.getByTestId('expenses-total')).toHaveTextContent('Spent this month: KES 1,700'))
    expect(screen.getByText('Feed: KES 1,200')).toBeInTheDocument()
    expect(screen.getByText('Vet: KES 500')).toBeInTheDocument()
    expect(screen.getByText(/Dairy meal 50 bags/)).toBeInTheDocument()
    expect(screen.getByText(/Deworming/)).toBeInTheDocument()
  })

  it('shows only the chosen month', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Expenses />, { route: '/money/expenses' })
    await db.expenses.bulkPut([
      expense({ id: 'e-now', amount_cents: 50_000 }),
      expense({ id: 'e-old', amount_cents: 99_900, spent_on: day(shiftMonth(thisMonth, -1), 20) }),
    ])

    await waitFor(() => expect(screen.getByTestId('expenses-total')).toHaveTextContent('KES 500'))
    await user.click(screen.getByRole('button', { name: 'Previous month' }))
    await waitFor(() => expect(screen.getByTestId('expenses-total')).toHaveTextContent('KES 999'))
  })

  it('deletes an expense after confirming', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Expenses />, { route: '/money/expenses' })
    await db.expenses.put(expense())
    vi.spyOn(window, 'confirm').mockReturnValue(true)

    await user.click(await screen.findByRole('button', { name: 'Delete' }))

    await waitFor(async () => expect(await db.expenses.count()).toBe(0))
    expect((await db.outbox.toArray())[0]).toMatchObject({ op: 'delete', id: 'e-1' })
  })

  it('keeps the expense when the owner says no', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Expenses />, { route: '/money/expenses' })
    await db.expenses.put(expense())
    vi.spyOn(window, 'confirm').mockReturnValue(false)

    await user.click(await screen.findByRole('button', { name: 'Delete' }))

    await waitFor(() => expect(window.confirm).toHaveBeenCalled())
    expect(await db.expenses.count()).toBe(1)
  })

  it('says how to correct a mistake', async () => {
    const { db } = renderInFarm(<Expenses />, { route: '/money/expenses' })
    await db.expenses.put(expense())
    expect(await screen.findByText('To correct a mistake, delete the expense and record it again.')).toBeInTheDocument()
  })

  it('says so when there are none', async () => {
    renderInFarm(<Expenses />, { route: '/money/expenses' })
    expect(await screen.findByText('No expenses this month.')).toBeInTheDocument()
  })

  it('a worker cannot delete', async () => {
    const { db } = renderInFarm(<Expenses />, { route: '/money/expenses', role: 'worker' })
    await db.expenses.put(expense())

    await screen.findByTestId('expenses-total')
    expect(screen.queryByRole('button', { name: 'Delete' })).not.toBeInTheDocument()
  })
})

import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, describe, expect, it, vi } from 'vitest'
import type { Animal } from '../db/records'
import { renderInFarm } from '../test/utils'
import { todayEAT } from '../lib/dates'
import { Milk } from './Milk'

const cow = (id: string, tag: string, name: string | null = null): Animal => ({
  id,
  tag,
  name,
  breed: null,
  date_of_birth: null,
  status: 'active',
  dam_id: null,
})

afterEach(() => {
  vi.restoreAllMocks()
  vi.useRealTimers()
})

describe('recording milk for the whole herd', () => {
  it('saves instantly, queues it for the server, and shows it in the day', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Milk />)

    await user.type(screen.getByLabelText('Litres'), '12.5')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    expect(await screen.findByRole('status')).toHaveTextContent('Saved: 12.5 L')

    const records = await db.milk_records.toArray()
    expect(records).toHaveLength(1)
    expect(records[0]).toMatchObject({ litres: '12.5', animal_id: null, recorded_on: todayEAT() })

    const queued = await db.outbox.toArray()
    expect(queued).toHaveLength(1)
    expect(queued[0]).toMatchObject({ table: 'milk_records', op: 'upsert', kind: 'create' })

    await waitFor(() => expect(screen.getByTestId('day-total')).toHaveTextContent('Total: 12.5 L'))
  })

  it('clears the field ready for the next entry', async () => {
    const user = userEvent.setup()
    renderInFarm(<Milk />)

    const input = screen.getByLabelText('Litres')
    await user.type(input, '8')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(input).toHaveValue(''))
    expect(input).toHaveFocus()
  })

  it('adds up several milkings', async () => {
    const user = userEvent.setup()
    renderInFarm(<Milk />)

    for (const value of ['12.5', '8.25', '10']) {
      await user.type(screen.getByLabelText('Litres'), value)
      await user.click(screen.getByRole('button', { name: 'Save' }))
      await screen.findByRole('status')
    }

    await waitFor(() => expect(screen.getByTestId('day-total')).toHaveTextContent('Total: 30.75 L'))
  })

  it('accepts a decimal comma', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Milk />)

    await user.type(screen.getByLabelText('Litres'), '12,5')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByRole('status')
    expect((await db.milk_records.toArray())[0]!.litres).toBe('12.5')
  })

  it.each(['', 'abc', '0', '100', '12.555'])('refuses %j and saves nothing', async (value) => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Milk />)

    if (value) await user.type(screen.getByLabelText('Litres'), value)
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Enter litres between 0.01 and 99.99.'))
    expect(await db.milk_records.count()).toBe(0)
    expect(await db.outbox.count()).toBe(0)
  })

  it('guesses the milking from the time of day', async () => {
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-11-25T12:30:00Z')) // 15:30 in Kenya

    renderInFarm(<Milk />)
    expect(screen.getByLabelText('Evening')).toBeChecked()
  })

  it('records the milking the person chose', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Milk />)

    await user.click(screen.getByLabelText('Midday'))
    await user.type(screen.getByLabelText('Litres'), '5')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByRole('status')
    expect((await db.milk_records.toArray())[0]!.session).toBe('midday')
  })
})

describe('recording milk for one cow', () => {
  async function withCows() {
    const user = userEvent.setup()
    const view = renderInFarm(<Milk />)
    await view.db.animals.bulkPut([cow('c-1', 'A001', 'Chepkoech'), cow('c-2', 'A002', 'Jepkorir')])
    await user.click(screen.getByLabelText('One cow'))
    // The dropdown appears at once but fills in a moment later, when the database answers.
    // Wait for the cows themselves, or a slower machine picks from an empty list.
    await screen.findByRole('option', { name: 'A002 Jepkorir' })
    return { user, ...view }
  }

  it('saves against the chosen cow', async () => {
    const { user, db } = await withCows()

    await user.selectOptions(await screen.findByLabelText('Cow'), 'c-1')
    await user.type(screen.getByLabelText('Litres'), '9')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByRole('status')
    expect((await db.milk_records.toArray())[0]).toMatchObject({ animal_id: 'c-1', litres: '9' })
  })

  it('moves on to the next cow after each save', async () => {
    const { user } = await withCows()

    const select = await screen.findByLabelText('Cow')
    await user.selectOptions(select, 'c-1')
    await user.type(screen.getByLabelText('Litres'), '9')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(select).toHaveValue('c-2'))
  })

  it('makes the person choose a cow', async () => {
    const { user, db } = await withCows()

    await screen.findByLabelText('Cow')
    await user.type(screen.getByLabelText('Litres'), '9')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Please choose a cow.'))
    expect(await db.milk_records.count()).toBe(0)
  })

  it('names the cow in the day list', async () => {
    const { user } = await withCows()

    await user.selectOptions(await screen.findByLabelText('Cow'), 'c-2')
    await user.type(screen.getByLabelText('Litres'), '7')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    const list = await screen.findByRole('list')
    expect(within(list).getByText(/A002 Jepkorir/)).toBeInTheDocument()
  })

  it('points to the Cows page when there are none', async () => {
    const user = userEvent.setup()
    renderInFarm(<Milk />)

    await user.click(screen.getByLabelText('One cow'))
    expect(await screen.findByText('Add your cows first on the Cows page.')).toBeInTheDocument()
  })
})

describe('correcting and deleting', () => {
  async function withRecord(role: 'owner' | 'worker' = 'owner') {
    const user = userEvent.setup()
    const view = renderInFarm(<Milk />, { role })
    await view.db.milk_records.put({
      id: 'm-1',
      animal_id: null,
      recorded_on: todayEAT(),
      session: 'morning',
      litres: '12.50',
      notes: null,
    })
    return { user, ...view }
  }

  it('corrects the litres', async () => {
    const { user, db } = await withRecord()

    await user.click(await screen.findByRole('button', { name: 'Edit' }))
    const input = screen.getByLabelText('Litres')
    expect(input).toHaveValue('12.5')

    await user.clear(input)
    await user.type(input, '14')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(async () => expect((await db.milk_records.get('m-1'))!.litres).toBe('14'))
    expect(await db.outbox.toArray()).toEqual([expect.objectContaining({ id: 'm-1', kind: 'update' })])
    await waitFor(() => expect(screen.getByTestId('day-total')).toHaveTextContent('Total: 14 L'))
  })

  it('rejects an invalid correction', async () => {
    const { user, db } = await withRecord()

    await user.click(await screen.findByRole('button', { name: 'Edit' }))
    await user.clear(screen.getByLabelText('Litres'))
    await user.type(screen.getByLabelText('Litres'), 'lots')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    expect(await screen.findByRole('alert')).toBeInTheDocument()
    expect((await db.milk_records.get('m-1'))!.litres).toBe('12.50')
  })

  it('lets the owner delete after confirming', async () => {
    const { user, db } = await withRecord()
    vi.spyOn(window, 'confirm').mockReturnValue(true)

    await user.click(await screen.findByRole('button', { name: 'Edit' }))
    await user.click(screen.getByRole('button', { name: 'Delete' }))

    await waitFor(async () => expect(await db.milk_records.count()).toBe(0))
    expect(await db.outbox.toArray()).toEqual([expect.objectContaining({ op: 'delete', id: 'm-1' })])
  })

  it('keeps the record when the owner says no', async () => {
    const { user, db } = await withRecord()
    vi.spyOn(window, 'confirm').mockReturnValue(false)

    await user.click(await screen.findByRole('button', { name: 'Edit' }))
    await user.click(screen.getByRole('button', { name: 'Delete' }))

    expect(await db.milk_records.count()).toBe(1)
  })

  it('does not offer delete to a worker, who can still correct', async () => {
    const { user } = await withRecord('worker')

    await user.click(await screen.findByRole('button', { name: 'Edit' }))
    expect(screen.queryByRole('button', { name: 'Delete' })).not.toBeInTheDocument()
    expect(screen.getByLabelText('Litres')).toBeInTheDocument()
  })
})

describe('who can record', () => {
  it('a co-op officer sees the milk but gets no form', async () => {
    const view = renderInFarm(<Milk />, { role: 'coop_officer' })
    await view.db.milk_records.put({ id: 'm-1', animal_id: null, recorded_on: todayEAT(), session: 'morning', litres: '10.00', notes: null })

    await waitFor(() => expect(screen.getByTestId('day-total')).toHaveTextContent('Total: 10 L'))
    expect(screen.queryByLabelText('Litres')).not.toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Edit' })).not.toBeInTheDocument()
  })

  it('speaks Swahili when asked', async () => {
    renderInFarm(<Milk />, { language: 'sw' })
    expect(screen.getByRole('heading', { name: 'Rekodi maziwa' })).toBeInTheDocument()
    expect(screen.getByLabelText('Lita')).toBeInTheDocument()
  })
})

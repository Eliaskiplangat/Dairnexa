import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it } from 'vitest'
import type { Animal, Insemination } from '../db/records'
import { todayEAT } from '../lib/dates'
import { renderInFarm } from '../test/utils'
import { Breeding } from './Breeding'

const cow = (overrides: Partial<Animal> = {}): Animal => ({
  id: 'cow-1',
  tag: 'A001',
  name: 'Nali',
  breed: null,
  date_of_birth: null,
  status: 'active',
  dam_id: null,
  ...overrides,
})

const insemination = (overrides: Partial<Insemination> = {}): Insemination => ({
  id: 'insemination-1',
  animal_id: 'cow-1',
  inseminated_on: '2026-10-01',
  method: 'ai',
  sire: null,
  technician: null,
  notes: null,
  ...overrides,
})

describe('recording breeding events', () => {
  it('records heat and queues it for the server', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Breeding />)
    await db.animals.put(cow())

    await screen.findByRole('option', { name: 'A001 — Nali' })
    await user.selectOptions(screen.getByLabelText('Cow'), 'cow-1')
    await user.type(screen.getByLabelText('Notes'), 'Standing nearby')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    expect(await screen.findByTestId('breeding-saved')).toHaveTextContent('Breeding event saved.')
    expect((await db.heat_events.toArray())[0]).toMatchObject({
      animal_id: 'cow-1',
      observed_on: todayEAT(),
      notes: 'Standing nearby',
    })
    expect((await db.outbox.toArray())[0]).toMatchObject({
      table: 'heat_events', op: 'upsert', kind: 'create',
    })
  })

  it('requires a cow before saving heat', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Breeding />)

    await user.click(screen.getByRole('button', { name: 'Save' }))

    expect(await screen.findByRole('alert')).toHaveTextContent('Choose a cow')
    expect(await db.heat_events.count()).toBe(0)
    expect(await db.outbox.count()).toBe(0)
  })

  it('records an insemination with method and details', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Breeding />)
    await db.animals.put(cow())

    await screen.findByRole('option', { name: 'A001 — Nali' })
    await user.selectOptions(screen.getByLabelText('What happened?'), 'insemination')
    await user.selectOptions(screen.getByLabelText('Cow'), 'cow-1')
    await user.selectOptions(screen.getByLabelText('Method'), 'bull')
    await user.type(screen.getByLabelText('Sire'), 'Bora')
    await user.type(screen.getByLabelText('Technician'), 'Mwangi')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByTestId('breeding-saved')
    expect((await db.inseminations.toArray())[0]).toMatchObject({
      animal_id: 'cow-1',
      inseminated_on: todayEAT(),
      method: 'bull',
      sire: 'Bora',
      technician: 'Mwangi',
    })
    expect((await db.outbox.toArray())[0]).toMatchObject({ table: 'inseminations', kind: 'create' })
  })

  it('records a pregnancy check against an insemination', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Breeding />)
    await db.animals.put(cow())
    await db.inseminations.put(insemination())

    await user.selectOptions(screen.getByLabelText('What happened?'), 'pregnancy')
    await screen.findByRole('option', { name: 'A001 — 2026-10-01' })
    await user.selectOptions(screen.getByLabelText('Insemination'), 'insemination-1')
    await user.selectOptions(screen.getByLabelText('Result'), 'pregnant')
    await user.selectOptions(screen.getByLabelText('Check method'), 'ultrasound')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByTestId('breeding-saved')
    expect((await db.pregnancy_checks.toArray())[0]).toMatchObject({
      animal_id: 'cow-1',
      insemination_id: 'insemination-1',
      checked_on: todayEAT(),
      result: 'pregnant',
      method: 'ultrasound',
    })
    expect((await db.outbox.toArray())[0]).toMatchObject({ table: 'pregnancy_checks', kind: 'create' })
  })

  it('requires an insemination before saving a pregnancy check', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Breeding />)

    await user.selectOptions(screen.getByLabelText('What happened?'), 'pregnancy')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    expect(await screen.findByRole('alert')).toHaveTextContent('Choose an insemination')
    expect(await db.pregnancy_checks.count()).toBe(0)
  })

  it('records a live calving and optional insemination', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Breeding />)
    await db.animals.put(cow())
    await db.inseminations.put(insemination())

    await screen.findByRole('option', { name: 'A001 — Nali' })
    await user.selectOptions(screen.getByLabelText('What happened?'), 'calving')
    await user.selectOptions(screen.getByLabelText('Cow'), 'cow-1')
    await user.selectOptions(screen.getByLabelText('Insemination (optional)'), 'insemination-1')
    await user.selectOptions(screen.getByLabelText('Calf sex'), 'male')
    await user.type(screen.getByLabelText('Notes'), 'Easy birth')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await screen.findByTestId('breeding-saved')
    expect((await db.calvings.toArray())[0]).toMatchObject({
      animal_id: 'cow-1',
      insemination_id: 'insemination-1',
      calved_on: todayEAT(),
      outcome: 'live',
      calf_sex: 'male',
      calf_id: null,
      notes: 'Easy birth',
    })
    expect((await db.outbox.toArray())[0]).toMatchObject({ table: 'calvings', kind: 'create' })
  })

  it('shows recent events after each save', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<Breeding />)
    await db.animals.put(cow())

    await screen.findByRole('option', { name: 'A001 — Nali' })
    await user.selectOptions(screen.getByLabelText('Cow'), 'cow-1')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByText('Heat')).toBeInTheDocument())
  })

  it('hides the recording form for co-op officers but keeps recent events visible', () => {
    renderInFarm(<Breeding />, { role: 'coop_officer' })
    expect(screen.queryByRole('button', { name: 'Save' })).not.toBeInTheDocument()
    expect(screen.getByRole('heading', { name: 'Recent events' })).toBeInTheDocument()
  })
})

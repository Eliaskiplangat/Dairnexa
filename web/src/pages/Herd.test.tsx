import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { Route } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import type { Animal } from '../db/records'
import { renderInFarm } from '../test/utils'
import { AnimalForm } from './AnimalForm'
import { Herd } from './Herd'

const animal = (overrides: Partial<Animal> = {}): Animal => ({
  id: 'c-1',
  tag: 'A001',
  name: 'Chepkoech',
  breed: 'Friesian',
  date_of_birth: null,
  status: 'active',
  dam_id: null,
  ...overrides,
})

afterEach(() => vi.restoreAllMocks())

describe('the cow list', () => {
  it('shows cows ordered by tag, with their status', async () => {
    const { db } = renderInFarm(<Herd />, { route: '/herd' })
    await db.animals.bulkPut([animal({ id: 'c-2', tag: 'B002', name: 'Mama', status: 'dry' }), animal()])

    const items = await screen.findAllByRole('link', { name: /A001|B002/ })
    expect(items[0]).toHaveTextContent('A001')
    expect(items[0]).toHaveTextContent('Chepkoech')
    expect(items[0]).toHaveTextContent('Milking')
    expect(items[1]).toHaveTextContent('B002')
    expect(items[1]).toHaveTextContent('Dry')
  })

  it('invites the first cow when there are none', async () => {
    renderInFarm(<Herd />, { route: '/herd' })
    expect(await screen.findByText('No cows yet. Add your first cow.')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: /Add a cow/ })).toHaveAttribute('href', '/herd/new')
  })

  it('hides "Add a cow" from roles that cannot edit the herd', async () => {
    renderInFarm(<Herd />, { route: '/herd', role: 'vet' })
    await screen.findByText('No cows yet. Add your first cow.')
    expect(screen.queryByRole('link', { name: /Add a cow/ })).not.toBeInTheDocument()
  })
})

describe('adding a cow', () => {
  const listPage = <Route path="/herd" element={<div>COW LIST</div>} />

  it('saves, queues it for the server, and returns to the list', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<AnimalForm />, { route: '/herd/new', extraRoutes: listPage })

    await user.type(screen.getByLabelText('Tag or number'), 'A001')
    await user.type(screen.getByLabelText(/Name/), 'Chepkoech')
    await user.type(screen.getByLabelText(/Breed/), 'Friesian')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    expect(await screen.findByText('COW LIST')).toBeInTheDocument()

    const [saved] = await db.animals.toArray()
    expect(saved).toMatchObject({ tag: 'A001', name: 'Chepkoech', breed: 'Friesian', status: 'active', dam_id: null })
    expect(saved!.id).toMatch(/^[0-9a-f-]{36}$/)

    const [queued] = await db.outbox.toArray()
    expect(queued).toMatchObject({ table: 'animals', id: saved!.id, op: 'upsert', kind: 'create' })
    expect(queued!.data).toMatchObject({ tag: 'A001', name: 'Chepkoech' })
  })

  it('needs a tag', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<AnimalForm />, { route: '/herd/new' })

    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Please enter the tag or number.'))
    expect(await db.animals.count()).toBe(0)
  })

  it('refuses a tag another cow already has, ignoring capitals and spaces', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<AnimalForm />, { route: '/herd/new' })
    await db.animals.put(animal({ tag: 'A001' }))

    await user.type(await screen.findByLabelText('Tag or number'), '  a001 ')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Another cow already has this tag.'))
    expect(await db.animals.count()).toBe(1)
  })

  it('stores blank optional fields as nothing, not as empty text', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<AnimalForm />, { route: '/herd/new', extraRoutes: <Route path="/herd" element={<div>LIST</div>} /> })

    await user.type(screen.getByLabelText('Tag or number'), 'A009')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByText('LIST')

    expect((await db.animals.toArray())[0]).toMatchObject({ name: null, breed: null, date_of_birth: null })
  })

  it('lets the farmer choose the status', async () => {
    const user = userEvent.setup()
    const { db } = renderInFarm(<AnimalForm />, { route: '/herd/new', extraRoutes: <Route path="/herd" element={<div>LIST</div>} /> })

    await user.type(screen.getByLabelText('Tag or number'), 'A010')
    await user.selectOptions(screen.getByLabelText('Status'), 'dry')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    await screen.findByText('LIST')

    expect((await db.animals.toArray())[0]!.status).toBe('dry')
  })
})

describe('changing a cow', () => {
  async function open(role: 'owner' | 'worker' = 'owner') {
    const user = userEvent.setup()
    const view = renderInFarm(<AnimalForm />, {
      route: '/herd/:id',
      at: '/herd/c-1',
      role,
      extraRoutes: <Route path="/herd" element={<div>COW LIST</div>} />,
    })
    await view.db.animals.put(animal())
    return { user, ...view }
  }

  it('shows what is there and saves the change as an update', async () => {
    const { user, db } = await open()

    const name = await screen.findByLabelText(/Name/)
    expect(name).toHaveValue('Chepkoech')
    expect(screen.getByLabelText('Tag or number')).toHaveValue('A001')

    await user.clear(name)
    await user.type(name, 'Mama')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    expect(await screen.findByText('COW LIST')).toBeInTheDocument()
    expect((await db.animals.get('c-1'))!.name).toBe('Mama')
    expect((await db.outbox.toArray())[0]).toMatchObject({ id: 'c-1', kind: 'update' })
  })

  it('may keep its own tag, but not take another cow\'s', async () => {
    const { user, db } = await open()
    await db.animals.put(animal({ id: 'c-2', tag: 'B002' }))

    const tag = await screen.findByLabelText('Tag or number')
    await user.click(screen.getByRole('button', { name: 'Save' }))
    expect(await screen.findByText('COW LIST')).toBeInTheDocument()

    expect(tag).toBeDefined()
  })

  it('refuses to take another cow\'s tag', async () => {
    const { user, db } = await open()
    await db.animals.put(animal({ id: 'c-2', tag: 'B002' }))

    const tag = await screen.findByLabelText('Tag or number')
    await user.clear(tag)
    await user.type(tag, 'B002')
    await user.click(screen.getByRole('button', { name: 'Save' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Another cow already has this tag.'))
    expect((await db.animals.get('c-1'))!.tag).toBe('A001')
  })

  it('lets the owner remove a cow after confirming', async () => {
    const { user, db } = await open()
    vi.spyOn(window, 'confirm').mockReturnValue(true)

    await user.click(await screen.findByRole('button', { name: 'Delete' }))

    expect(await screen.findByText('COW LIST')).toBeInTheDocument()
    expect(await db.animals.count()).toBe(0)
    expect((await db.outbox.toArray())[0]).toMatchObject({ op: 'delete', id: 'c-1' })
  })

  it('keeps the cow when the owner says no', async () => {
    const { user, db } = await open()
    vi.spyOn(window, 'confirm').mockReturnValue(false)

    await user.click(await screen.findByRole('button', { name: 'Delete' }))

    await waitFor(() => expect(window.confirm).toHaveBeenCalled())
    expect(await db.animals.count()).toBe(1)
  })

  it('does not offer removal to a worker', async () => {
    await open('worker')
    await screen.findByLabelText('Tag or number')
    expect(screen.queryByRole('button', { name: 'Delete' })).not.toBeInTheDocument()
  })

  it('says so when the cow does not exist', async () => {
    renderInFarm(<AnimalForm />, { route: '/herd/:id', at: '/herd/nope' })
    expect(await screen.findByText('This cow was not found.')).toBeInTheDocument()
  })
})

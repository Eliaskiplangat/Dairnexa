import { beforeEach, describe, expect, it, vi } from 'vitest'
import { getCursor, getFarmDb, type FarmDB } from './db'
import { discardOutboxItem, failedItems, onLocalChange, pendingCount, removeRecord, retryOutboxItem, saveRecord } from './repo'
import type { Animal, MilkRecord } from './records'

let counter = 0
let db: FarmDB

beforeEach(() => {
  counter += 1
  db = getFarmDb(`repo-test-${counter}`)
})

const animal = (overrides: Partial<Animal> = {}): Animal => ({
  id: 'a-1',
  tag: 'A001',
  name: 'Chepkoech',
  breed: null,
  date_of_birth: null,
  status: 'active',
  dam_id: null,
  ...overrides,
})

const milk = (overrides: Partial<MilkRecord> = {}): MilkRecord => ({
  id: 'm-1',
  animal_id: null,
  recorded_on: '2026-11-25',
  session: 'morning',
  litres: '12.5',
  notes: null,
  ...overrides,
})

describe('saveRecord', () => {
  it('writes the row and queues an upsert together', async () => {
    await saveRecord(db, 'animals', animal(), 'create')

    expect(await db.animals.get('a-1')).toMatchObject({ tag: 'A001' })
    const [item] = await db.outbox.toArray()
    expect(item).toMatchObject({ table: 'animals', id: 'a-1', op: 'upsert', kind: 'create', rev: 0 })
  })

  it('never sends server-owned fields', async () => {
    await saveRecord(db, 'animals', animal({ updated_at: '2026-11-25T10:00:00Z' }), 'update')

    const [item] = await db.outbox.toArray()
    expect(item!.data).not.toHaveProperty('id')
    expect(item!.data).not.toHaveProperty('updated_at')
    expect(item!.data).toMatchObject({ tag: 'A001', name: 'Chepkoech' })
  })

  it('merges repeated saves of one record into a single queued change', async () => {
    await saveRecord(db, 'milk_records', milk(), 'create')
    await saveRecord(db, 'milk_records', milk({ litres: '14' }), 'update')
    await saveRecord(db, 'milk_records', milk({ litres: '15' }), 'update')

    const items = await db.outbox.toArray()
    expect(items).toHaveLength(1)
    expect(items[0]).toMatchObject({ kind: 'create', rev: 2, data: expect.objectContaining({ litres: '15' }) })
    expect((await db.milk_records.get('m-1'))!.litres).toBe('15')
  })

  it('keeps the original place in the queue, so a cow still precedes her milk', async () => {
    await saveRecord(db, 'animals', animal(), 'create')
    await saveRecord(db, 'milk_records', milk({ animal_id: 'a-1' }), 'create')
    await saveRecord(db, 'animals', animal({ name: 'Renamed' }), 'update')

    const items = await db.outbox.orderBy('seq').toArray()
    expect(items.map((i) => i.table)).toEqual(['animals', 'milk_records'])
  })

  it('an edit to a record the server already has is queued as an update', async () => {
    await saveRecord(db, 'animals', animal(), 'update')
    expect((await db.outbox.toArray())[0]!.kind).toBe('update')
  })

  it('queues separate changes for separate records', async () => {
    await saveRecord(db, 'animals', animal({ id: 'a-1' }), 'create')
    await saveRecord(db, 'animals', animal({ id: 'a-2', tag: 'A002' }), 'create')
    expect(await db.outbox.count()).toBe(2)
  })

  it('tells listeners a change was made', async () => {
    const listener = vi.fn()
    const stop = onLocalChange(listener)
    await saveRecord(db, 'animals', animal(), 'create')
    stop()
    await saveRecord(db, 'animals', animal({ id: 'a-2' }), 'create')

    expect(listener).toHaveBeenCalledTimes(1)
  })

  it('is atomic: nothing is written if queueing fails', async () => {
    const spy = vi.spyOn(db.outbox, 'add').mockRejectedValueOnce(new Error('disk full'))

    await expect(saveRecord(db, 'animals', animal(), 'create')).rejects.toThrow('disk full')
    expect(await db.animals.count()).toBe(0)
    spy.mockRestore()
  })
})

describe('removeRecord', () => {
  it('removes the row and queues a delete', async () => {
    await db.animals.put(animal())
    await removeRecord(db, 'animals', 'a-1')

    expect(await db.animals.count()).toBe(0)
    expect((await db.outbox.toArray())[0]).toMatchObject({ op: 'delete', kind: 'delete', id: 'a-1' })
  })

  it('turns a queued create into a delete rather than silently dropping it', async () => {
    await saveRecord(db, 'milk_records', milk(), 'create')
    await removeRecord(db, 'milk_records', 'm-1')

    const items = await db.outbox.toArray()
    expect(items).toHaveLength(1)
    expect(items[0]).toMatchObject({ op: 'delete', kind: 'delete' })
    expect(items[0]!.data).toBeUndefined()
  })
})

describe('failed changes', () => {
  async function failOne() {
    await saveRecord(db, 'milk_records', milk(), 'create')
    const [item] = await db.outbox.toArray()
    await db.outbox.update(item!.seq!, { failed: { code: 'validation', errors: { litres: ['too many'] }, at: 1 } })
    return item!.seq!
  }

  it('are counted separately from pending ones', async () => {
    await failOne()
    await saveRecord(db, 'animals', animal(), 'create')

    expect(await pendingCount(db)).toBe(1)
    expect(await failedItems(db)).toHaveLength(1)
  })

  it('editing the record gives the change another chance', async () => {
    await failOne()
    await saveRecord(db, 'milk_records', milk({ litres: '10' }), 'update')

    expect(await failedItems(db)).toHaveLength(0)
    expect(await pendingCount(db)).toBe(1)
  })

  it('retry clears the failure', async () => {
    const seq = await failOne()
    await retryOutboxItem(db, seq)
    expect(await pendingCount(db)).toBe(1)
  })

  it('discarding a rejected create removes the record the server never accepted', async () => {
    const seq = await failOne()
    await discardOutboxItem(db, seq)

    expect(await db.outbox.count()).toBe(0)
    expect(await db.milk_records.count()).toBe(0)
  })

  it('discarding a rejected edit resets the cursor so the server version returns', async () => {
    await saveRecord(db, 'animals', animal(), 'update')
    const [item] = await db.outbox.toArray()
    await db.outbox.update(item!.seq!, { failed: { code: 'validation', at: 1 } })
    await db.meta.put({ key: 'cursor', value: 500 })

    await discardOutboxItem(db, item!.seq!)

    expect(await db.outbox.count()).toBe(0)
    expect(await getCursor(db)).toBe(0)
    expect(await db.animals.get('a-1')).toBeDefined()
  })
})

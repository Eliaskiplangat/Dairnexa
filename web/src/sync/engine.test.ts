import { beforeEach, describe, expect, it } from 'vitest'
import { getCursor, getFarmDb, getLastSyncedAt, type FarmDB } from '../db/db'
import type { Animal, MilkRecord } from '../db/records'
import { failedItems, pendingCount, saveRecord } from '../db/repo'
import { FakeServer } from '../test/fakeServer'
import { syncOnce } from './engine'

let counter = 0
let db: FarmDB
let server: FakeServer

beforeEach(() => {
  counter += 1
  db = getFarmDb(`engine-test-${counter}`)
  server = new FakeServer()
})

const animal = (id: string, tag: string, extra: Partial<Animal> = {}): Animal => ({
  id,
  tag,
  name: null,
  breed: null,
  date_of_birth: null,
  status: 'active',
  dam_id: null,
  ...extra,
})

const milk = (id: string, litres: string, extra: Partial<MilkRecord> = {}): MilkRecord => ({
  id,
  animal_id: null,
  recorded_on: '2026-11-25',
  session: 'morning',
  litres,
  notes: null,
  ...extra,
})

const sync = (options = {}) => syncOnce(db, 'farm-1', server, options)

describe('pushing', () => {
  it('sends queued changes in the order they were made and clears the outbox', async () => {
    await saveRecord(db, 'animals', animal('a-1', 'A001'), 'create')
    await saveRecord(db, 'milk_records', milk('m-1', '12.5', { animal_id: 'a-1' }), 'create')

    const outcome = await sync()

    expect(outcome).toEqual({ status: 'ok', pushed: 2, rejected: 0, pulled: 2 })
    expect(server.pushCalls).toHaveLength(1)
    expect(server.pushCalls[0]!.map((m) => m.table)).toEqual(['animals', 'milk_records'])
    expect(server.pushCalls[0]![0]).toEqual({ table: 'animals', op: 'upsert', id: 'a-1', data: expect.objectContaining({ tag: 'A001' }) })
    expect(await db.outbox.count()).toBe(0)
  })

  it('sends deletes', async () => {
    server.external('animals', { id: 'a-1', tag: 'A001' })
    await sync()

    const { removeRecord } = await import('../db/repo')
    await removeRecord(db, 'animals', 'a-1')
    await sync()

    expect(server.get('animals', 'a-1')!.deleted).toBe(true)
    expect(await db.animals.count()).toBe(0)
  })

  it('splits a large outbox into batches, still in order', async () => {
    for (let n = 1; n <= 5; n++) await saveRecord(db, 'animals', animal(`a-${n}`, `A00${n}`), 'create')

    const outcome = await sync({ pushBatch: 2 })

    expect(outcome.pushed).toBe(5)
    expect(server.pushCalls.map((call) => call.map((m) => m.id))).toEqual([['a-1', 'a-2'], ['a-3', 'a-4'], ['a-5']])
  })

  it('records when the last successful sync happened', async () => {
    expect(await getLastSyncedAt(db)).toBeNull()
    await sync()
    expect(await getLastSyncedAt(db)).toBeGreaterThan(0)
  })
})

describe('pulling', () => {
  it('brings server changes into the local tables and remembers the cursor', async () => {
    server.external('animals', { id: 'a-1', tag: 'A001', name: 'Mama' })
    server.external('milk_records', { id: 'm-1', recorded_on: '2026-11-25', session: 'morning', litres: '12.50' })

    const outcome = await sync()

    expect(outcome).toMatchObject({ status: 'ok', pulled: 2 })
    expect((await db.animals.get('a-1'))!.name).toBe('Mama')
    expect((await db.milk_records.get('m-1'))!.litres).toBe('12.50')
    expect(await getCursor(db)).toBe(2)
  })

  it('pulls in pages until there is nothing more', async () => {
    for (let n = 1; n <= 7; n++) server.external('animals', { id: `a-${n}`, tag: `A00${n}` })

    const outcome = await sync({ pullLimit: 3 })

    expect(outcome.pulled).toBe(7)
    expect(await db.animals.count()).toBe(7)
    expect(server.pullCalls).toEqual([0, 3, 6])
    expect(await getCursor(db)).toBe(7)
  })

  it('only asks for what is new next time', async () => {
    server.external('animals', { id: 'a-1', tag: 'A001' })
    await sync()
    server.external('animals', { id: 'a-2', tag: 'A002' })

    const outcome = await sync()

    expect(outcome.pulled).toBe(1)
    expect(server.pullCalls.at(-1)).toBe(1)
  })

  it('applies deletions as tombstones', async () => {
    server.external('animals', { id: 'a-1', tag: 'A001' })
    await sync()
    server.external('animals', { id: 'a-1', tag: 'A001' }, true)

    await sync()

    expect(await db.animals.count()).toBe(0)
  })

  it('never stores tombstone bookkeeping fields', async () => {
    server.external('animals', { id: 'a-1', tag: 'A001', deleted_at: null, sync_cursor: 9 })
    await sync()

    const stored = (await db.animals.get('a-1'))!
    expect(stored).not.toHaveProperty('deleted_at')
    expect(stored).not.toHaveProperty('sync_cursor')
  })

  it('ignores tables this version of the app does not know', async () => {
    server.external('unicorns', { id: 'u-1' })
    server.external('animals', { id: 'a-1', tag: 'A001' })

    const outcome = await sync()

    expect(outcome.status).toBe('ok')
    expect(await db.animals.count()).toBe(1)
    expect(await getCursor(db)).toBe(2)
  })

  it("gets the phone's own changes back, with the server's fields added", async () => {
    await saveRecord(db, 'animals', animal('a-1', 'A001'), 'create')
    await sync()

    expect((await db.animals.get('a-1'))!.updated_at).toBe('now')
  })

  it('shares data between two phones', async () => {
    const other = getFarmDb(`engine-test-${counter}-other`)

    await saveRecord(db, 'animals', animal('a-1', 'A001', { name: 'Mama' }), 'create')
    await sync()
    await syncOnce(other, 'farm-1', server)

    expect((await other.animals.get('a-1'))!.name).toBe('Mama')
  })
})

describe('when the connection fails', () => {
  it('keeps every change when offline during the push', async () => {
    await saveRecord(db, 'animals', animal('a-1', 'A001'), 'create')
    server.nextFailures.push('offline')

    const outcome = await sync()

    expect(outcome.status).toBe('offline')
    expect(await db.outbox.count()).toBe(1)
    expect(await db.animals.count()).toBe(1)
  })

  it('delivers everything once the connection returns', async () => {
    await saveRecord(db, 'animals', animal('a-1', 'A001'), 'create')
    server.nextFailures.push('offline')
    await sync()

    const outcome = await sync()

    expect(outcome).toMatchObject({ status: 'ok', pushed: 1 })
    expect(server.get('animals', 'a-1')).toBeDefined()
    expect(await db.outbox.count()).toBe(0)
  })

  it('keeps pushed changes when offline during the pull, and does not advance the cursor', async () => {
    await saveRecord(db, 'animals', animal('a-1', 'A001'), 'create')
    server.nextFailures.push() // push succeeds...
    const original = server.pull.bind(server)
    server.pull = async () => ({ ok: false, reason: 'offline' }) // ...pull fails

    const outcome = await sync()
    server.pull = original

    expect(outcome).toMatchObject({ status: 'offline', pushed: 1 })
    expect(await db.outbox.count()).toBe(0)
    expect(await getCursor(db)).toBe(0)
    expect(await getLastSyncedAt(db)).toBeNull()
  })

  it('a lost acknowledgement is harmless: the retry creates no duplicate', async () => {
    await saveRecord(db, 'milk_records', milk('m-1', '12.5'), 'create')
    server.dropNextPushReply = true

    const first = await sync()
    expect(first.status).toBe('offline')
    expect(server.live('milk_records')).toHaveLength(1) // the server did get it
    expect(await db.outbox.count()).toBe(1) // the phone does not know that

    const second = await sync()

    expect(second.status).toBe('ok')
    expect(server.live('milk_records')).toHaveLength(1)
    expect(await db.outbox.count()).toBe(0)
  })

  it('reports an expired session without losing anything', async () => {
    await saveRecord(db, 'animals', animal('a-1', 'A001'), 'create')
    server.nextFailures.push('unauthorized')

    const outcome = await sync()

    expect(outcome.status).toBe('unauthorized')
    expect(await db.outbox.count()).toBe(1)
  })

  it('reports a server error without losing anything', async () => {
    await saveRecord(db, 'animals', animal('a-1', 'A001'), 'create')
    server.nextFailures.push('server')

    const outcome = await sync()

    expect(outcome.status).toBe('error')
    expect(await db.outbox.count()).toBe(1)
  })

  it('refuses to guess when the server answers with the wrong number of results', async () => {
    await saveRecord(db, 'animals', animal('a-1', 'A001'), 'create')
    await saveRecord(db, 'animals', animal('a-2', 'A002'), 'create')
    server.push = async () => ({ ok: true, data: { results: [{ table: 'animals', id: 'a-1', status: 'ok' }] } })

    const outcome = await sync()

    expect(outcome.status).toBe('error')
    expect(await db.outbox.count()).toBe(2)
  })
})

describe('when the server refuses a change', () => {
  it('flags it, keeps it, and carries on with the rest', async () => {
    await saveRecord(db, 'milk_records', milk('m-bad', '12.5'), 'create')
    await saveRecord(db, 'milk_records', milk('m-good', '8'), 'create')
    server.rejectIds.add('m-bad')

    const outcome = await sync()

    expect(outcome).toMatchObject({ status: 'ok', pushed: 1, rejected: 1 })
    const [failed] = await failedItems(db)
    expect(failed).toMatchObject({ id: 'm-bad', failed: { code: 'validation', errors: { litres: ['is invalid'] } } })
    expect(await pendingCount(db)).toBe(0)
    expect(server.get('milk_records', 'm-good')).toBeDefined()
  })

  it('does not keep resending a refused change', async () => {
    await saveRecord(db, 'milk_records', milk('m-bad', '12.5'), 'create')
    server.rejectIds.add('m-bad')

    await sync()
    server.pushCalls.length = 0
    await sync()
    await sync()

    expect(server.pushCalls).toHaveLength(0)
  })

  it('still shows the person their own record', async () => {
    await saveRecord(db, 'milk_records', milk('m-bad', '12.5'), 'create')
    server.rejectIds.add('m-bad')
    await sync()

    expect(await db.milk_records.get('m-bad')).toBeDefined()
  })

  it('sends it again after the person edits it', async () => {
    await saveRecord(db, 'milk_records', milk('m-bad', '12.5'), 'create')
    server.rejectIds.add('m-bad')
    await sync()

    server.rejectIds.clear()
    await saveRecord(db, 'milk_records', milk('m-bad', '10'), 'update')
    const outcome = await sync()

    expect(outcome).toMatchObject({ status: 'ok', pushed: 1 })
    expect(server.get('milk_records', 'm-bad')!.record.litres).toBe('10')
  })
})

describe('edits made during a sync', () => {
  it('an edit made while the push is in flight is not lost', async () => {
    await saveRecord(db, 'milk_records', milk('m-1', '12.5'), 'create')

    server.beforePushReply = async () => {
      await saveRecord(db, 'milk_records', milk('m-1', '20'), 'update')
    }

    await sync()

    // Without the revision check, the acknowledgement for the OLD version would have
    // deleted the NEWER edit from the outbox and 20 would never reach the server.
    expect(server.get('milk_records', 'm-1')!.record.litres).toBe('20')
    expect(server.pushCalls).toHaveLength(2)
    expect(server.pushCalls[1]![0]!.data).toMatchObject({ litres: '20' })
    expect(await db.outbox.count()).toBe(0)
    expect((await db.milk_records.get('m-1'))!.litres).toBe('20')
  })

  it("a pulled change never overwrites an edit that has not been sent yet", async () => {
    server.external('animals', { id: 'a-1', tag: 'A001', name: 'Server name' })
    await sync()

    await saveRecord(db, 'animals', animal('a-1', 'A001', { name: 'My edit' }), 'update')
    server.external('animals', { id: 'a-1', tag: 'A001', name: 'Someone else' })
    server.nextFailures.push('offline') // cannot push yet, but the pull below still works

    await sync()
    server.nextFailures.length = 0
    await syncOnce(db, 'farm-1', { push: async () => ({ ok: false, reason: 'offline' }), pull: server.pull.bind(server) })

    expect((await db.animals.get('a-1'))!.name).toBe('My edit')
  })

  it('then the person\'s edit wins once it is sent', async () => {
    server.external('animals', { id: 'a-1', tag: 'A001', name: 'Server name' })
    await sync()

    await saveRecord(db, 'animals', animal('a-1', 'A001', { name: 'My edit' }), 'update')
    await sync()

    expect(server.get('animals', 'a-1')!.record.name).toBe('My edit')
    expect((await db.animals.get('a-1'))!.name).toBe('My edit')
  })

  it('a record deleted on the server stays deleted even if edited offline', async () => {
    server.external('animals', { id: 'a-1', tag: 'A001' })
    await sync()

    server.external('animals', { id: 'a-1', tag: 'A001' }, true)
    await saveRecord(db, 'animals', animal('a-1', 'A001', { name: 'Edited offline' }), 'update')

    await sync() // push accepted-and-ignored, then the tombstone arrives

    expect(server.get('animals', 'a-1')!.deleted).toBe(true)
    expect(await db.animals.count()).toBe(0)
  })
})

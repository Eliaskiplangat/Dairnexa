import { afterEach, describe, expect, it } from 'vitest'
import { closeAllDbs, getFarmDb } from '../db/db'
import type { MilkSale } from '../db/records'
import { recordSalePayment, saveRecord } from '../db/repo'
import { FakeServer } from '../test/fakeServer'
import { syncOnce } from './engine'

afterEach(async () => {
  await closeAllDbs()
})

const unpaidSale: MilkSale = {
  id: 's-1',
  buyer_id: null,
  sold_on: '2026-12-02',
  litres: '100',
  price_cents: 4500,
  amount_cents: 450_000,
  paid_cents: 0,
  notes: null,
}

let counter = 0

/** A phone and a server that already agree about one unpaid sale. */
async function setup() {
  const farmId = `payments-test-farm-${++counter}-${Date.now()}`
  const db = getFarmDb(farmId)
  const server = new FakeServer()
  server.external('milk_sales', { ...unpaidSale })
  await syncOnce(db, farmId, server)
  return { farmId, db, server }
}

const payment = (id: string, cents: number) => ({
  id,
  sale_id: 's-1',
  amount_cents: cents,
  paid_on: '2026-12-02',
  source: 'manual' as const,
})

describe('payments sync as their own records', () => {
  it('a payment made offline and an M-Pesa payment on the server both count', async () => {
    const { farmId, db, server } = await setup()

    // M-Pesa pays KES 1,000 on the server while the phone is offline.
    server.external('milk_sales', { ...unpaidSale, paid_cents: 100_000 })
    // The phone records KES 500 by hand, offline.
    await recordSalePayment(db, 's-1', payment('p-1', 50_000))

    expect(await syncOnce(db, farmId, server)).toMatchObject({ status: 'ok', rejected: 0 })

    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(150_000)
    expect((server.get('milk_sales', 's-1')!.record as unknown as MilkSale).paid_cents).toBe(150_000)
    expect(await db.sale_payments.count()).toBe(1)
  })

  it('sends only the payment, never a new total for the sale', async () => {
    const { farmId, db, server } = await setup()
    await recordSalePayment(db, 's-1', payment('p-1', 100_000))

    await syncOnce(db, farmId, server)

    const sent = server.pushCalls.flat()
    expect(sent).toHaveLength(1)
    expect(sent[0]).toMatchObject({ table: 'sale_payments', op: 'upsert', id: 'p-1' })
    expect(sent[0]!.data).not.toHaveProperty('paid_cents')
  })

  it('a payment whose reply was lost is not counted twice', async () => {
    const { farmId, db, server } = await setup()
    await recordSalePayment(db, 's-1', payment('p-1', 100_000))

    server.dropNextPushReply = true
    expect((await syncOnce(db, farmId, server)).status).toBe('offline')
    expect(await db.outbox.count()).toBe(1) // the phone never heard back, so it still holds it

    expect((await syncOnce(db, farmId, server)).status).toBe('ok')

    expect(server.live('sale_payments')).toHaveLength(1)
    expect((server.get('milk_sales', 's-1')!.record as unknown as MilkSale).paid_cents).toBe(100_000)
    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(100_000)
  })

  it('a stale total from an old phone cannot erase a payment', async () => {
    const { farmId, db, server } = await setup()
    server.external('milk_sales', { ...unpaidSale, paid_cents: 100_000 })

    // An old-style save: the phone still thinks nothing was paid and sends that total.
    await saveRecord(db, 'milk_sales', { ...unpaidSale, paid_cents: 0 }, 'update')
    await syncOnce(db, farmId, server)

    expect((server.get('milk_sales', 's-1')!.record as unknown as MilkSale).paid_cents).toBe(100_000)
    expect((await db.milk_sales.get('s-1'))!.paid_cents).toBe(100_000)
  })

  it('a payment that would overpay the sale is refused and flagged', async () => {
    const { farmId, db, server } = await setup()
    await recordSalePayment(db, 's-1', payment('p-1', 450_001))

    expect(await syncOnce(db, farmId, server)).toMatchObject({ rejected: 1 })
    expect(server.live('sale_payments')).toHaveLength(0)
  })

  it('a typed M-Pesa code travels with the payment', async () => {
    const { farmId, db, server } = await setup()
    await recordSalePayment(db, 's-1', { ...payment('p-1', 100_000), receipt: 'QGH7XYZ123', source: 'mpesa_reported' })

    await syncOnce(db, farmId, server)

    expect(server.get('sale_payments', 'p-1')!.record).toMatchObject({ receipt: 'QGH7XYZ123', source: 'mpesa_reported' })
  })

  it('a code already recorded elsewhere is refused and flagged', async () => {
    const { farmId, db, server } = await setup()
    server.external('sale_payments', {
      id: 'p-other',
      sale_id: 's-1',
      amount_cents: 50_000,
      paid_on: '2026-12-02',
      source: 'mpesa_reported',
      receipt: 'QGH7XYZ123',
    })
    await recordSalePayment(db, 's-1', { ...payment('p-1', 50_000), receipt: 'QGH7XYZ123', source: 'mpesa_reported' })

    expect(await syncOnce(db, farmId, server)).toMatchObject({ rejected: 1 })
    expect(server.live('sale_payments')).toHaveLength(1)
  })
})

import type { FarmDB } from './db'
import type { OutboxItem, SalePayment, TableRecords, WritableTable } from './records'

/**
 * Every change the app makes goes through here. A change is written to the local table
 * and queued in the outbox in ONE transaction, so the screen updates instantly and the
 * change can never be saved without also being queued for the server.
 */

type Listener = () => void
const listeners = new Set<Listener>()

/** The sync scheduler subscribes to this so a save triggers a sync soon after. */
export function onLocalChange(listener: Listener): () => void {
  listeners.add(listener)
  return () => {
    listeners.delete(listener)
  }
}

function emitLocalChange() {
  for (const listener of listeners) listener()
}

/** Fields that belong to the server and are never sent back. */
const SERVER_OWNED = new Set(['id', 'updated_at', 'deleted_at', 'sync_cursor'])

function toData(record: object): Record<string, unknown> {
  return Object.fromEntries(Object.entries(record).filter(([key]) => !SERVER_OWNED.has(key)))
}

type NewItem = Pick<OutboxItem, 'table' | 'id' | 'op' | 'kind' | 'data'>

/**
 * Queues a change, merging with one already queued for the same record, so there is
 * never more than one pending change per record. The merged change keeps its place in
 * the queue, which matters because a cow must reach the server before its milk records.
 */
async function enqueue(db: FarmDB, item: NewItem): Promise<void> {
  const existing = await db.outbox.where('[table+id]').equals([item.table, item.id]).first()

  if (!existing) {
    await db.outbox.add({ ...item, rev: 0, created_at: Date.now() })
    return
  }

  if (item.op === 'delete') {
    // Even a change the server may never have received is sent as a delete: deleting
    // something that does not exist is harmless, but a lost acknowledgement could mean
    // the server did create it.
    await db.outbox.put({ ...existing, op: 'delete', kind: 'delete', data: undefined, rev: existing.rev + 1, failed: undefined })
    return
  }

  await db.outbox.put({
    ...existing,
    op: 'upsert',
    data: item.data,
    // Still a create if the server has not yet acknowledged the first save.
    kind: existing.kind === 'create' ? 'create' : item.kind,
    rev: existing.rev + 1,
    failed: undefined,
  })
}

export async function saveRecord<T extends WritableTable>(
  db: FarmDB,
  table: T,
  record: TableRecords[T],
  kind: 'create' | 'update',
): Promise<void> {
  await db.transaction('rw', [db.table(table), db.outbox], async () => {
    await db.table(table).put(record)
    await enqueue(db, { table, id: record.id, op: 'upsert', kind, data: toData(record) })
  })
  emitLocalChange()
}

export async function removeRecord(db: FarmDB, table: WritableTable, id: string): Promise<void> {
  await db.transaction('rw', [db.table(table), db.outbox], async () => {
    await db.table(table).delete(id)
    await enqueue(db, { table, id, op: 'delete', kind: 'delete' })
  })
  emitLocalChange()
}

/**
 * Records a payment received for a sale. The payment is its own record, queued as an
 * insert with its own id, so a retry can never count it twice and a payment made
 * elsewhere (M-Pesa, another phone) can never be overwritten.
 *
 * The sale's total on the phone is updated directly and is NOT queued: the server works
 * the real total out from its ledger and sends it back on the next sync. Queuing the new
 * total as well would count the payment twice.
 */
export async function recordSalePayment(db: FarmDB, saleId: string, payment: SalePayment): Promise<void> {
  await db.transaction('rw', [db.sale_payments, db.milk_sales, db.outbox], async () => {
    const sale = await db.milk_sales.get(saleId)
    if (!sale) return

    await db.sale_payments.put(payment)
    await db.milk_sales.update(saleId, { paid_cents: sale.paid_cents + payment.amount_cents })
    await enqueue(db, { table: 'sale_payments', id: payment.id, op: 'upsert', kind: 'create', data: toData(payment) })
  })
  emitLocalChange()
}

/** Changes the server refused for good. The person needs to see these. */
export function failedItems(db: FarmDB): Promise<OutboxItem[]> {
  return db.outbox.filter((item) => item.failed !== undefined).toArray()
}

export function pendingCount(db: FarmDB): Promise<number> {
  return db.outbox.filter((item) => item.failed === undefined).count()
}

/**
 * Gives up on a refused change. A record the server never accepted is removed from the
 * phone; for an edit or delete, the cursor is reset so the next sync brings back the
 * server's version.
 */
export async function discardOutboxItem(db: FarmDB, seq: number): Promise<void> {
  await db.transaction('rw', db.tables, async () => {
    const item = await db.outbox.get(seq)
    if (!item) return

    await db.outbox.delete(seq)

    if (item.kind === 'create') {
      await db.table(item.table).delete(item.id)
    } else {
      await db.meta.put({ key: 'cursor', value: 0 })
    }
  })
  emitLocalChange()
}

/** Tries a refused change again, e.g. after the person fixed the cause. */
export async function retryOutboxItem(db: FarmDB, seq: number): Promise<void> {
  const item = await db.outbox.get(seq)
  if (!item) return
  await db.outbox.put({ ...item, failed: undefined, rev: item.rev + 1 })
  emitLocalChange()
}

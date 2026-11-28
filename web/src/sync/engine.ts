import { getCursor, type FarmDB } from '../db/db'
import { SYNC_TABLES, type OutboxItem, type TableName } from '../db/records'
import type { ApiFailure, Change, Mutation, SyncApi, SyncOutcome } from './types'

const DEFAULT_PUSH_BATCH = 200
const DEFAULT_PULL_LIMIT = 200

export interface SyncOptions {
  pushBatch?: number
  pullLimit?: number
}

const KNOWN_TABLES = new Set<string>(SYNC_TABLES)

function outcomeFor(failure: ApiFailure, counts: Pick<SyncOutcome, 'pushed' | 'rejected' | 'pulled'>): SyncOutcome {
  if (failure.reason === 'offline') return { status: 'offline', ...counts }
  if (failure.reason === 'unauthorized') return { status: 'unauthorized', ...counts }
  return { status: 'error', ...counts }
}

function toMutation(item: OutboxItem): Mutation {
  return item.op === 'delete'
    ? { table: item.table, op: 'delete', id: item.id }
    : { table: item.table, op: 'upsert', id: item.id, data: item.data ?? {} }
}

/**
 * One full sync: send what is waiting, then fetch what changed on the server.
 *
 * Safe to run any time and to repeat: every change has a client-generated id, so
 * resending can never duplicate anything. Stops quietly when offline; the scheduler
 * simply tries again later.
 */
export async function syncOnce(
  db: FarmDB,
  farmId: string,
  api: SyncApi,
  options: SyncOptions = {},
): Promise<SyncOutcome> {
  const pushBatch = options.pushBatch ?? DEFAULT_PUSH_BATCH
  const pullLimit = options.pullLimit ?? DEFAULT_PULL_LIMIT
  const counts = { pushed: 0, rejected: 0, pulled: 0 }

  // ---- Push ----
  for (;;) {
    const batch = await db.outbox
      .orderBy('seq')
      .filter((item) => item.failed === undefined)
      .limit(pushBatch)
      .toArray()

    if (batch.length === 0) break

    const response = await api.push(farmId, batch.map(toMutation))
    if (!response.ok) return outcomeFor(response, counts)

    const { results } = response.data
    // Results are in the same order as the mutations. A mismatch means something is
    // badly wrong, and guessing would risk losing changes.
    if (results.length !== batch.length) return { status: 'error', ...counts }

    await db.transaction('rw', db.outbox, async () => {
      for (const [index, item] of batch.entries()) {
        const result = results[index]!
        const current = await db.outbox.get(item.seq!)

        // The person edited this record while the request was in flight: leave the
        // newer edit queued; it goes out in the next round.
        if (!current || current.rev !== item.rev) continue

        if (result.status === 'ok') {
          await db.outbox.delete(item.seq!)
          counts.pushed += 1
        } else {
          await db.outbox.update(item.seq!, {
            failed: { code: result.code ?? 'unknown', errors: result.errors, at: Date.now() },
          })
          counts.rejected += 1
        }
      }
    })
  }

  // ---- Pull ----
  let cursor = await getCursor(db)

  for (;;) {
    const response = await api.pull(farmId, cursor, pullLimit)
    if (!response.ok) return outcomeFor(response, counts)

    const page = response.data
    await applyChanges(db, page.changes, page.cursor)

    cursor = page.cursor
    counts.pulled += page.changes.length

    if (!page.has_more) break
  }

  await db.meta.put({ key: 'lastSyncedAt', value: Date.now() })
  return { status: 'ok', ...counts }
}

/**
 * Applies a page of server changes and saves the new cursor in the same transaction,
 * so the phone can never record progress it did not actually make.
 *
 * A record with a change still waiting in the outbox is skipped: the person's own
 * edit wins until it has been sent, and the server's reply to it arrives on a later pull.
 */
async function applyChanges(db: FarmDB, changes: Change[], cursor: number): Promise<void> {
  await db.transaction('rw', db.tables, async () => {
    const waiting = new Set((await db.outbox.toArray()).map((item) => `${item.table}:${item.id}`))

    for (const change of changes) {
      if (!KNOWN_TABLES.has(change.table)) continue // a table this app version does not know yet

      const table = db.table(change.table as TableName)
      const id = change.record.id

      if (waiting.has(`${change.table}:${id}`)) continue

      if (change.op === 'delete') {
        await table.delete(id)
      } else {
        // Tombstone bookkeeping fields are not part of what the app displays.
        const { deleted_at: _deletedAt, sync_cursor: _syncCursor, ...record } = change.record
        await table.put(record)
      }
    }

    await db.meta.put({ key: 'cursor', value: cursor })
  })
}

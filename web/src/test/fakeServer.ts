import type { ApiResult, Change, Mutation, PullPage, PushResult, SyncApi } from '../sync/types'

/**
 * A small in-memory stand-in for the real server, following the same rules as
 * Cheboin.Sync: a global cursor, tombstones, per-mutation results, idempotent writes,
 * deletes win. Used to test the sync engine end to end without a network.
 */
export class FakeServer implements SyncApi {
  tables = new Map<string, Map<string, { record: Record<string, unknown>; cursor: number; deleted: boolean }>>()
  cursor = 0
  pushCalls: Mutation[][] = []
  pullCalls: number[] = []

  /** Reject these ids with a validation error. */
  rejectIds = new Set<string>()
  /** Fail the next calls with this failure instead of answering. */
  nextFailures: Array<'offline' | 'unauthorized' | 'server'> = []
  /** Run once before the next push is answered (to simulate edits made mid-request). */
  beforePushReply?: () => Promise<void>
  /** Pretend the reply to a push got lost: the server applied it, the phone never heard. */
  dropNextPushReply = false

  private bucket(table: string) {
    let b = this.tables.get(table)
    if (!b) {
      b = new Map()
      this.tables.set(table, b)
    }
    return b
  }

  /** A change made elsewhere (another phone, the REST API). */
  external(table: string, record: Record<string, unknown> & { id: string }, deleted = false) {
    this.cursor += 1
    this.bucket(table).set(record.id, { record: { ...record, updated_at: 'now' }, cursor: this.cursor, deleted })
  }

  get(table: string, id: string) {
    return this.bucket(table).get(id)
  }

  live(table: string) {
    return [...this.bucket(table).values()].filter((row) => !row.deleted)
  }

  private fail(): ApiResult<never> | null {
    const next = this.nextFailures.shift()
    if (!next) return null
    return next === 'server' ? { ok: false, reason: 'server', status: 500 } : { ok: false, reason: next }
  }

  async push(_farmId: string, mutations: Mutation[]): Promise<ApiResult<{ results: PushResult[] }>> {
    const failure = this.fail()
    if (failure) return failure

    this.pushCalls.push(mutations)
    const results: PushResult[] = []

    for (const m of mutations) {
      if (this.rejectIds.has(m.id)) {
        results.push({ table: m.table, id: m.id, status: 'error', code: 'validation', errors: { litres: ['is invalid'] } })
        continue
      }

      const bucket = this.bucket(m.table)
      const existing = bucket.get(m.id)

      if (m.op === 'delete') {
        if (existing && !existing.deleted) {
          this.cursor += 1
          bucket.set(m.id, { ...existing, deleted: true, cursor: this.cursor })
        }
      } else if (existing?.deleted) {
        // deletes win: accepted and ignored
      } else {
        this.cursor += 1
        bucket.set(m.id, {
          record: { ...(existing?.record ?? {}), ...m.data, id: m.id, updated_at: 'now' },
          cursor: this.cursor,
          deleted: false,
        })
      }
      results.push({ table: m.table, id: m.id, status: 'ok' })
    }

    if (this.beforePushReply) {
      const hook = this.beforePushReply
      this.beforePushReply = undefined
      await hook()
    }

    if (this.dropNextPushReply) {
      this.dropNextPushReply = false
      return { ok: false, reason: 'offline' }
    }

    return { ok: true, data: { results } }
  }

  async pull(_farmId: string, cursor: number, limit: number): Promise<ApiResult<PullPage>> {
    const failure = this.fail()
    if (failure) return failure

    this.pullCalls.push(cursor)

    const all: Change[] = []
    for (const [table, bucket] of this.tables) {
      for (const row of bucket.values()) {
        if (row.cursor > cursor) {
          all.push({
            table,
            op: row.deleted ? 'delete' : 'upsert',
            cursor: row.cursor,
            record: row.deleted ? { id: row.record.id as string, deleted_at: 'now' } : (row.record as Change['record']),
          })
        }
      }
    }

    all.sort((a, b) => a.cursor - b.cursor)
    const changes = all.slice(0, limit)

    return {
      ok: true,
      data: {
        changes,
        cursor: changes.length > 0 ? changes[changes.length - 1]!.cursor : cursor,
        has_more: all.length > limit,
      },
    }
  }
}

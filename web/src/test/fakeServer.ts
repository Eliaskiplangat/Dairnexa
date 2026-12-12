import type { ApiResult, Change, Mutation, PullPage, PushResult, SyncApi } from '../sync/types'

/**
 * A small in-memory stand-in for the real server, following the same rules as
 * Dairnexa.Sync: a global cursor, tombstones, per-mutation results, idempotent writes,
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

  /**
   * Sales follow the server's rules (Dairnexa.Sync.Mutations): the server works out the
   * amount itself, a new sale may carry its payment (saved together or not at all), and
   * an existing sale only ever takes a new paid_cents.
   */
  private upsertSale(m: Mutation): PushResult {
    const bucket = this.bucket('milk_sales')
    const existing = bucket.get(m.id)
    const data = m.data ?? {}
    const ok: PushResult = { table: m.table, id: m.id, status: 'ok' }
    const invalid = (field: string): PushResult => ({
      table: m.table,
      id: m.id,
      status: 'error',
      code: 'validation',
      errors: { [field]: ['is invalid'] },
    })

    if (existing?.deleted) return ok // deletes win

    if (!existing) {
      const [whole = '0', fraction = ''] = String(data.litres ?? '0').split('.')
      const hundredths = BigInt(whole || '0') * 100n + BigInt(fraction.padEnd(2, '0').slice(0, 2))
      const price = BigInt(Number(data.price_cents ?? 0))
      const amount = Number((hundredths * price + 50n) / 100n)
      const paid = typeof data.paid_cents === 'number' ? data.paid_cents : 0

      if (hundredths <= 0n) return invalid('litres')
      if (paid > amount) return invalid('paid_cents')

      this.cursor += 1
      bucket.set(m.id, {
        record: {
          id: m.id,
          buyer_id: data.buyer_id ?? null,
          sold_on: data.sold_on,
          litres: data.litres,
          price_cents: Number(data.price_cents),
          amount_cents: amount,
          paid_cents: paid,
          notes: data.notes ?? null,
          updated_at: 'now',
        },
        cursor: this.cursor,
        deleted: false,
      })
      return ok
    }

    if (typeof data.paid_cents === 'number') {
      if (data.paid_cents > (existing.record.amount_cents as number)) return invalid('paid_cents')
      // Totals only ever go up: a stale value must not erase a payment made elsewhere.
      if (data.paid_cents <= (existing.record.paid_cents as number)) return ok
      this.cursor += 1
      bucket.set(m.id, {
        record: { ...existing.record, paid_cents: data.paid_cents, updated_at: 'now' },
        cursor: this.cursor,
        deleted: false,
      })
    }
    return ok
  }

  /**
   * Payments follow the server's rules (Dairnexa.Sync.Mutations): create-only and
   * idempotent on their id, the sale's total is the sum of its payments, and a payment
   * that would overpay the sale is refused.
   */
  private upsertPayment(m: Mutation): PushResult {
    const bucket = this.bucket('sale_payments')
    const sales = this.bucket('milk_sales')
    const data = m.data ?? {}
    const ok: PushResult = { table: m.table, id: m.id, status: 'ok' }

    if (bucket.has(m.id)) return ok // already recorded: a retry changes nothing

    const sale = sales.get(String(data.sale_id))
    const cents = data.amount_cents
    if (!sale || sale.deleted || typeof cents !== 'number' || cents <= 0) {
      return { table: m.table, id: m.id, status: 'error', code: 'invalid' }
    }

    // An M-Pesa code is checked like the server does: tidied up, well-formed, never used twice.
    const rawCode = typeof data.receipt === 'string' ? data.receipt.trim().toUpperCase() : null
    if (rawCode !== null && rawCode !== '' && !/^[A-Z0-9]{8,12}$/.test(rawCode)) {
      return { table: m.table, id: m.id, status: 'error', code: 'validation', errors: { receipt: ['is not a valid M-Pesa code'] } }
    }
    const receipt = rawCode || null
    if (receipt && this.live('sale_payments').some((row) => row.record.receipt === receipt)) {
      return { table: m.table, id: m.id, status: 'error', code: 'validation', errors: { receipt: ['has already been taken'] } }
    }

    const total = (sale.record.paid_cents as number) + cents
    if (total > (sale.record.amount_cents as number)) {
      return { table: m.table, id: m.id, status: 'error', code: 'validation', errors: { paid_cents: ['is invalid'] } }
    }

    this.cursor += 1
    bucket.set(m.id, {
      record: {
        id: m.id,
        sale_id: sale.record.id,
        amount_cents: cents,
        paid_on: data.paid_on ?? null,
        source: receipt ? 'mpesa_reported' : 'manual',
        receipt,
        updated_at: 'now',
      },
      cursor: this.cursor,
      deleted: false,
    })

    this.cursor += 1
    sales.set(String(sale.record.id), {
      record: { ...sale.record, paid_cents: total, updated_at: 'now' },
      cursor: this.cursor,
      deleted: false,
    })
    return ok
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

      if (m.table === 'milk_sales' && m.op === 'upsert') {
        results.push(this.upsertSale(m))
        continue
      }

      if (m.table === 'sale_payments' && m.op === 'upsert') {
        results.push(this.upsertPayment(m))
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

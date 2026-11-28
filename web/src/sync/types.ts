/**
 * The sync protocol as the app sees it. See docs/sync-protocol.md.
 * Keeping it behind this small interface lets the engine be tested without a network.
 */

export type ApiFailure =
  | { ok: false; reason: 'offline' }
  | {
      ok: false
      reason: 'unauthorized' | 'forbidden' | 'not_found' | 'validation' | 'rate_limited' | 'server'
      status?: number
      body?: unknown
    }

export type ApiResult<T> = { ok: true; data: T } | ApiFailure

export interface Mutation {
  table: string
  op: 'upsert' | 'delete'
  id: string
  data?: Record<string, unknown>
}

export interface PushResult {
  table: string | null
  id: string | null
  status: 'ok' | 'error'
  code?: string
  errors?: Record<string, string[]>
}

export interface Change {
  table: string
  op: 'upsert' | 'delete'
  cursor: number
  record: Record<string, unknown> & { id: string }
}

export interface PullPage {
  changes: Change[]
  cursor: number
  has_more: boolean
}

export interface SyncApi {
  push(farmId: string, mutations: Mutation[]): Promise<ApiResult<{ results: PushResult[] }>>
  pull(farmId: string, cursor: number, limit: number): Promise<ApiResult<PullPage>>
}

export interface SyncOutcome {
  status: 'ok' | 'offline' | 'unauthorized' | 'error'
  /** Changes the server accepted. */
  pushed: number
  /** Changes the server refused for good (they stay on the phone, flagged). */
  rejected: number
  /** Changes received from the server. */
  pulled: number
}

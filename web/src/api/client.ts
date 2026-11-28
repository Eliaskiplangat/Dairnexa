import createClient from 'openapi-fetch'
import type { paths } from './schema'
import type { ApiResult } from '../sync/types'

export type ApiClient = ReturnType<typeof createClient<paths>>

export interface ClientOptions {
  /** Where the API lives. Defaults to /api (proxied to the server in development). */
  baseUrl?: string
  getToken: () => string | null
  /** For tests. */
  fetch?: typeof fetch
  /** A request that has not answered by then counts as being offline. */
  timeoutMs?: number
}

const DEFAULT_TIMEOUT_MS = 20_000

export function createApiClient(options: ClientOptions): ApiClient {
  const baseUrl = options.baseUrl ?? import.meta.env.VITE_API_URL ?? '/api'
  const timeoutMs = options.timeoutMs ?? DEFAULT_TIMEOUT_MS
  const realFetch = options.fetch ?? ((input: Request) => fetch(input))

  // On a weak mobile connection a request can hang for minutes. Give up instead, so
  // syncing is never stuck behind one dead request.
  const fetchWithTimeout = async (input: Request): Promise<Response> => {
    const controller = new AbortController()
    const timer = setTimeout(() => controller.abort(), timeoutMs)
    try {
      return await realFetch(new Request(input, { signal: controller.signal }))
    } finally {
      clearTimeout(timer)
    }
  }

  const client = createClient<paths>({ baseUrl, fetch: fetchWithTimeout })

  client.use({
    onRequest({ request }) {
      const token = options.getToken()
      if (token) request.headers.set('Authorization', `Bearer ${token}`)
      return request
    },
  })

  return client
}

type Settled<T> = { data?: T; error?: unknown; response: Response }

/**
 * Runs one request and turns every outcome into a plain value, so callers never need
 * try/catch: a thrown network error (no signal, timeout, DNS) is simply "offline".
 */
export async function call<T>(run: () => Promise<Settled<T>>): Promise<ApiResult<T>> {
  let settled: Settled<T>
  try {
    settled = await run()
  } catch {
    return { ok: false, reason: 'offline' }
  }

  const { data, error, response } = settled
  if (response.ok) return { ok: true, data: data as T }

  const status = response.status
  if (status === 401) return { ok: false, reason: 'unauthorized', status, body: error }
  if (status === 403) return { ok: false, reason: 'forbidden', status, body: error }
  if (status === 404) return { ok: false, reason: 'not_found', status, body: error }
  if (status === 422) return { ok: false, reason: 'validation', status, body: error }
  if (status === 429) return { ok: false, reason: 'rate_limited', status, body: error }
  return { ok: false, reason: 'server', status, body: error }
}

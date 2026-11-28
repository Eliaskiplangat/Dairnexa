import { describe, expect, it, vi } from 'vitest'
import { call, createApiClient } from './client'
import { createAuthApi } from './authApi'
import { createSyncApi } from './syncApi'

const BASE = 'http://localhost/api'

function respond(status: number, body?: unknown) {
  return vi.fn(async (_request: Request) =>
    body === undefined
      ? new Response(null, { status })
      : new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } }),
  )
}

function clientWith(fetchMock: ReturnType<typeof vi.fn>, token: string | null = 'tok-123', timeoutMs?: number) {
  return createApiClient({ baseUrl: BASE, getToken: () => token, fetch: fetchMock as unknown as typeof fetch, timeoutMs })
}

describe('sync requests', () => {
  it('push posts the mutations with the bearer token', async () => {
    const fetchMock = respond(200, { results: [{ table: 'animals', id: 'a-1', status: 'ok' }] })
    const api = createSyncApi(clientWith(fetchMock))

    const result = await api.push('farm-1', [{ table: 'animals', op: 'upsert', id: 'a-1', data: { tag: 'A001' } }])

    expect(result).toEqual({ ok: true, data: { results: [{ table: 'animals', id: 'a-1', status: 'ok' }] } })

    const request = fetchMock.mock.calls[0]![0]
    expect(request.method).toBe('POST')
    expect(request.url).toBe(`${BASE}/farms/farm-1/sync/push`)
    expect(request.headers.get('authorization')).toBe('Bearer tok-123')
    expect(await request.json()).toEqual({
      mutations: [{ table: 'animals', op: 'upsert', id: 'a-1', data: { tag: 'A001' } }],
    })
  })

  it('pull sends the cursor and limit', async () => {
    const fetchMock = respond(200, { changes: [], cursor: 5, has_more: false })
    const api = createSyncApi(clientWith(fetchMock))

    const result = await api.pull('farm-1', 5, 200)

    expect(result).toEqual({ ok: true, data: { changes: [], cursor: 5, has_more: false } })
    const url = new URL(fetchMock.mock.calls[0]![0].url)
    expect(url.pathname).toBe('/api/farms/farm-1/sync/pull')
    expect(url.searchParams.get('cursor')).toBe('5')
    expect(url.searchParams.get('limit')).toBe('200')
  })

  it('sends no Authorization header when signed out', async () => {
    const fetchMock = respond(200, { status: 'code_sent' })
    await createAuthApi(clientWith(fetchMock, null)).requestOtp('0712345678')

    expect(fetchMock.mock.calls[0]![0].headers.get('authorization')).toBeNull()
  })
})

describe('turning outcomes into results', () => {
  it.each([
    [401, 'unauthorized'],
    [403, 'forbidden'],
    [404, 'not_found'],
    [422, 'validation'],
    [429, 'rate_limited'],
    [500, 'server'],
    [502, 'server'],
  ])('HTTP %i is %s', async (status, reason) => {
    const api = createSyncApi(clientWith(respond(status, { error: 'x' })))
    const result = await api.pull('farm-1', 0, 200)

    expect(result).toMatchObject({ ok: false, reason, status })
  })

  it('keeps the error body so the caller can explain', async () => {
    const api = createAuthApi(clientWith(respond(401, { error: 'invalid_code', message: 'wrong' }), null))
    const result = await api.verifyOtp('0712345678', '000000')

    expect(result).toMatchObject({ ok: false, reason: 'unauthorized', body: { error: 'invalid_code' } })
  })

  it('a thrown network error means offline', async () => {
    const fetchMock = vi.fn(async () => {
      throw new TypeError('Failed to fetch')
    })
    const result = await createSyncApi(clientWith(fetchMock)).pull('farm-1', 0, 200)

    expect(result).toEqual({ ok: false, reason: 'offline' })
  })

  it('a request that never answers is given up on as offline', async () => {
    const hang = vi.fn((request: Request) => new Promise<Response>((_resolve, reject) => {
      request.signal.addEventListener('abort', () => reject(new DOMException('aborted', 'AbortError')))
    }))

    const result = await createSyncApi(clientWith(hang, 'tok', 30)).pull('farm-1', 0, 200)

    expect(result).toEqual({ ok: false, reason: 'offline' })
  })

  it('an empty success (204) is still a success', async () => {
    const result = await createAuthApi(clientWith(respond(204))).logout()
    expect(result.ok).toBe(true)
  })

  it('call() never throws', async () => {
    const result = await call(async () => {
      throw new Error('boom')
    })
    expect(result).toEqual({ ok: false, reason: 'offline' })
  })
})

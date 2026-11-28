import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { getFarmDb } from '../db/db'
import type { Animal } from '../db/records'
import { saveRecord } from '../db/repo'
import { createSyncController } from './controller'
import type { SyncApi, SyncOutcome } from './types'

const api = {} as SyncApi
const ok: SyncOutcome = { status: 'ok', pushed: 0, rejected: 0, pulled: 0 }
const failing = (status: SyncOutcome['status']): SyncOutcome => ({ status, pushed: 0, rejected: 0, pulled: 0 })

// Not faked by the fake timers, and not in the browser typings, hence the cast.
const nodeSetImmediate = (globalThis as unknown as { setImmediate: (callback: () => void) => void }).setImmediate

let counter = 0
const animal: Animal = { id: 'a-1', tag: 'A001', name: null, breed: null, date_of_birth: null, status: 'active', dam_id: null }

function setup(run = vi.fn(async () => ok)) {
  counter += 1
  const db = getFarmDb(`controller-test-${counter}`)
  const controller = createSyncController({ db, farmId: 'f', api, run, debounceMs: 300, intervalMs: 60_000 })
  return { db, controller, run }
}

/**
 * Moves fake time forward, then lets real work (the in-memory IndexedDB) finish. Without
 * the second part, a sync that has "finished" would still be wrapping up when the next
 * event arrived, which is not what happens on a real phone.
 */
async function settle(ms = 0) {
  await vi.advanceTimersByTimeAsync(ms)
  for (let i = 0; i < 60; i++) await new Promise<void>((resolve) => nodeSetImmediate(resolve))
}

/** A sync run that finishes only when the test says so. */
function controllableRun() {
  const finishers: Array<(outcome: SyncOutcome) => void> = []
  let concurrent = 0
  let peak = 0
  const run = vi.fn(() => {
    concurrent += 1
    peak = Math.max(peak, concurrent)
    return new Promise<SyncOutcome>((resolve) => {
      finishers.push((outcome) => {
        concurrent -= 1
        resolve(outcome)
      })
    })
  })
  return { run, finishers, peak: () => peak }
}

beforeEach(() => {
  // Only the timers the controller uses. Faking everything would also stop the
  // in-memory IndexedDB, which schedules its own work.
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval'] })
})

afterEach(() => {
  vi.useRealTimers()
})

describe('when it syncs', () => {
  it('syncs once, shortly after starting', async () => {
    const { controller, run } = setup()
    controller.start()

    expect(run).not.toHaveBeenCalled()
    await settle(300)
    expect(run).toHaveBeenCalledTimes(1)
    controller.stop()
  })

  it('a burst of saves becomes a single sync', async () => {
    const { controller, run, db } = setup()
    controller.start()
    await settle(300)
    run.mockClear()

    await saveRecord(db, 'animals', { ...animal, id: 'a-1' }, 'create')
    await saveRecord(db, 'animals', { ...animal, id: 'a-2' }, 'create')
    await saveRecord(db, 'animals', { ...animal, id: 'a-3' }, 'create')
    await settle(300)

    expect(run).toHaveBeenCalledTimes(1)
    controller.stop()
  })

  it('syncs when the connection comes back', async () => {
    const { controller, run } = setup()
    controller.start()
    await settle(300)
    run.mockClear()

    window.dispatchEvent(new Event('online'))
    await settle(300)

    expect(run).toHaveBeenCalledTimes(1)
    controller.stop()
  })

  it('syncs when the app returns to the foreground', async () => {
    const { controller, run } = setup()
    controller.start()
    await settle(300)
    run.mockClear()

    document.dispatchEvent(new Event('visibilitychange'))
    await settle(300)

    expect(run).toHaveBeenCalledTimes(1)
    controller.stop()
  })

  it('checks for changes on a timer while open', async () => {
    const { controller, run } = setup()
    controller.start()
    await settle(300)
    run.mockClear()

    await settle(60_000 + 300)

    expect(run).toHaveBeenCalledTimes(1)
    controller.stop()
  })

  it('syncNow does not wait for the debounce', async () => {
    const { controller, run } = setup()
    await controller.syncNow()
    expect(run).toHaveBeenCalledTimes(1)
  })

  it('stops reacting once stopped', async () => {
    const { controller, run, db } = setup()
    controller.start()
    await settle(300)
    controller.stop()
    run.mockClear()

    await saveRecord(db, 'animals', animal, 'create')
    window.dispatchEvent(new Event('online'))
    await settle(120_000)

    expect(run).not.toHaveBeenCalled()
  })
})

describe('one at a time', () => {
  it('never runs two syncs at once, and runs again for what arrived mid-sync', async () => {
    const { run, finishers, peak } = controllableRun()
    const { controller } = setup(run)

    const first = controller.syncNow()
    const second = controller.syncNow() // arrives while the first is running
    await settle()
    expect(run).toHaveBeenCalledTimes(1)

    finishers[0]!(ok)
    await settle()
    expect(run).toHaveBeenCalledTimes(2) // the follow-up for the second request

    finishers[1]!(ok)
    await Promise.all([first, second])
    expect(peak()).toBe(1)
  })

  it('does not hammer a failing server with immediate retries', async () => {
    const { run, finishers } = controllableRun()
    const { controller } = setup(run)

    const done = controller.syncNow()
    void controller.syncNow() // arrives mid-sync
    await settle()

    finishers[0]!(failing('error'))
    await done
    await settle()

    expect(run).toHaveBeenCalledTimes(1)
  })
})

describe('status', () => {
  it('tells the screen what is happening', async () => {
    const { run, finishers } = controllableRun()
    const { controller } = setup(run)
    const seen: string[] = []
    controller.subscribe(() => seen.push(controller.getState().status))

    const done = controller.syncNow()
    expect(controller.getState().status).toBe('syncing')

    finishers[0]!(ok)
    await done

    expect(controller.getState().status).toBe('idle')
    expect(seen).toEqual(['syncing', 'idle'])
  })

  it.each(['offline', 'error', 'unauthorized'] as const)('shows %s', async (status) => {
    const { controller } = setup(vi.fn(async () => failing(status)))
    await controller.syncNow()
    expect(controller.getState().status).toBe(status)
  })

  it('stops syncing automatically once the session has expired', async () => {
    const run = vi.fn(async () => failing('unauthorized'))
    const { controller } = setup(run)
    controller.start()
    await settle(300)
    run.mockClear()

    window.dispatchEvent(new Event('online'))
    await settle(180_000)

    expect(run).not.toHaveBeenCalled()
    controller.stop()
  })

  it('remembers when the last good sync was', async () => {
    const { controller, db } = setup()
    await db.meta.put({ key: 'lastSyncedAt', value: 12345 })
    await controller.syncNow()
    expect(controller.getState().lastSyncedAt).toBe(12345)
  })
})

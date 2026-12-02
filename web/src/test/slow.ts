/**
 * Stress mode: `npm run test:slow` makes the in-memory database answer after a small random
 * delay, like a cheap phone. `SLOW_DB=1` delays up to 12ms; a bigger number (SLOW_DB=30) is the
 * maximum delay in milliseconds. A test that only passes when the database is instant has a race
 * in it, and this is how those are found. Must load before fake-indexeddb.
 */
if (process.env.SLOW_DB) {
  const requested = Number(process.env.SLOW_DB)
  const maxDelay = requested > 1 ? requested : 12
  const realSetTimeout = globalThis.setTimeout
  ;(globalThis as { setImmediate: unknown }).setImmediate = (callback: (...args: unknown[]) => void, ...args: unknown[]) =>
    realSetTimeout(callback, Math.random() * maxDelay, ...args)
}

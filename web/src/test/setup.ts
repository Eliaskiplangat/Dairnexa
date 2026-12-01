import 'fake-indexeddb/auto'
import '@testing-library/jest-dom/vitest'
import { afterEach, beforeAll } from 'vitest'
import { cleanup } from '@testing-library/react'

afterEach(() => {
  cleanup()
})

/**
 * React warns when state changes outside act(). Screens here read from IndexedDB through
 * live queries, which update a moment after a database write, so the warning fires even
 * when the test is correct: every assertion uses findBy/waitFor, which retry until the
 * screen has caught up. Turning the flag off silences that one warning and nothing else.
 * Testing Library still wraps its own calls (render, user events) in act() as usual.
 */
beforeAll(() => {
  ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = false
})

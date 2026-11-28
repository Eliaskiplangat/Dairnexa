/// <reference types="node" />
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { ALL_PERMISSIONS, can, type Role } from './permissions'

const ROLES: Role[] = ['owner', 'worker', 'vet', 'coop_officer']

interface Operation {
  'x-permission'?: string
  description?: string
}

/**
 * The server describes who may do what in docs/openapi.json (generated from its own
 * permission table). The app mirrors it only to hide buttons, so this test keeps the two
 * in step: if a role changes on the server, this fails until the app is updated.
 */
// Tests run from the web/ folder; the spec lives next door in docs/.
const spec = JSON.parse(readFileSync(resolve(process.cwd(), '../docs/openapi.json'), 'utf8')) as { paths: Record<string, Record<string, Operation>> }

const operations = Object.values(spec.paths).flatMap((methods) => Object.values(methods))
const guarded = operations.filter((operation) => operation['x-permission'])

describe('permissions mirror the server', () => {
  it('knows exactly the permissions the server uses', () => {
    const used = new Set(guarded.map((operation) => operation['x-permission']))
    expect([...used].sort()).toEqual([...ALL_PERMISSIONS].sort())
  })

  it('agrees with the server on which roles may do what', () => {
    for (const operation of guarded) {
      const permission = operation['x-permission'] as (typeof ALL_PERMISSIONS)[number]
      const match = /\(roles: ([a-z_, ]+)\)/.exec(operation.description ?? '')
      expect(match, `no role list in the description of ${permission}`).not.toBeNull()

      const allowed = match![1]!.split(',').map((role) => role.trim())
      for (const role of ROLES) {
        expect(can(role, permission), `${role} / ${permission}`).toBe(allowed.includes(role))
      }
    }
  })

  it('nobody can do anything when there is no role', () => {
    for (const permission of ALL_PERMISSIONS) {
      expect(can(null, permission)).toBe(false)
      expect(can(undefined, permission)).toBe(false)
    }
  })
})

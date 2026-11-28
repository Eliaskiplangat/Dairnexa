/**
 * What each role may do. The server is the authority and enforces all of this; the app
 * mirrors it only to hide buttons a person cannot use. A test compares this table with
 * docs/openapi.json, so the two cannot drift apart unnoticed.
 */
export type Role = 'owner' | 'worker' | 'vet' | 'coop_officer'

export type Permission =
  | 'view_herd'
  | 'edit_herd'
  | 'delete_animal'
  | 'view_milk'
  | 'record_milk'
  | 'delete_milk'
  | 'view_reproduction'
  | 'record_reproduction'
  | 'view_money'
  | 'manage_money'

export const ALL_PERMISSIONS: Permission[] = [
  'view_herd',
  'edit_herd',
  'delete_animal',
  'view_milk',
  'record_milk',
  'delete_milk',
  'view_reproduction',
  'record_reproduction',
  'view_money',
  'manage_money',
]

const ROLE_PERMISSIONS: Record<Exclude<Role, 'owner'>, Permission[]> = {
  worker: ['view_herd', 'edit_herd', 'view_milk', 'record_milk', 'view_reproduction', 'record_reproduction'],
  vet: ['view_herd', 'view_reproduction', 'record_reproduction'],
  coop_officer: ['view_milk'],
}

export function can(role: Role | null | undefined, permission: Permission): boolean {
  if (!role) return false
  if (role === 'owner') return true
  return ROLE_PERMISSIONS[role]?.includes(permission) ?? false
}

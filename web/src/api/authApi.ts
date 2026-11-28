import { call, type ApiClient } from './client'

/** Sign-in, profile and farm creation. These need a connection; everything else works offline. */
export function createAuthApi(client: ApiClient) {
  return {
    requestOtp: (phone: string) => call(() => client.POST('/auth/otp', { body: { phone } })),

    verifyOtp: (phone: string, code: string, device?: string) =>
      call(() => client.POST('/auth/verify', { body: { phone, code, device } })),

    me: () => call(() => client.GET('/me')),

    updateProfile: (profile: { name?: string; language?: 'en' | 'sw' }) =>
      call(() => client.PATCH('/me', { body: profile })),

    createFarm: (name: string, location?: string) =>
      call(() => client.POST('/farms', { body: { name, location: location || undefined } })),

    logout: () => call(() => client.DELETE('/auth/session')),
  }
}

export type AuthApi = ReturnType<typeof createAuthApi>

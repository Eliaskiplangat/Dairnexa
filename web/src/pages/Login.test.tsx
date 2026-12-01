import { screen, waitFor } from '@testing-library/react'
import { render } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { AuthApi } from '../api/authApi'
import { AuthProvider, type Services } from '../auth/AuthContext'
import { loadSession } from '../auth/session'
import { I18nProvider } from '../i18n'
import type { ApiResult } from '../sync/types'
import { Login } from './Login'

type Result<T> = ApiResult<T>
const ok = <T,>(data: T): Result<T> => ({ ok: true, data })
const fail = (reason: 'offline' | 'unauthorized' | 'validation' | 'rate_limited' | 'server', extra: { status?: number; body?: unknown } = {}): Result<never> =>
  reason === 'offline' ? { ok: false, reason } : { ok: false, reason, ...extra }

const user = { id: 'u-1', phone: '+254712345678', name: 'Elias', language: 'en' as const }
const farm = { id: 'f-1', name: 'Ruto Dairy', location: 'Cheboin', role: 'owner' as const }

function setup(overrides: Partial<Record<keyof AuthApi, unknown>> = {}) {
  const auth = {
    requestOtp: vi.fn(async () => ok({ status: 'code_sent' })),
    verifyOtp: vi.fn(async () => ok({ token: 'tok-1', new_user: false, user })),
    me: vi.fn(async () => ok({ user, farms: [farm] })),
    updateProfile: vi.fn(),
    createFarm: vi.fn(),
    logout: vi.fn(async () => ok(undefined)),
    ...overrides,
  } as unknown as AuthApi

  const services: Services = { auth, sync: {} as Services['sync'] }

  render(
    <I18nProvider initial="en">
      <AuthProvider services={services} initialSession={null}>
        <MemoryRouter initialEntries={['/login']}>
          <Routes>
            <Route path="/login" element={<Login />} />
            <Route path="/" element={<div>HOME PAGE</div>} />
            <Route path="/onboarding" element={<div>ONBOARDING PAGE</div>} />
          </Routes>
        </MemoryRouter>
      </AuthProvider>
    </I18nProvider>,
  )

  return { auth, userEvent: userEvent.setup() }
}

async function enterPhone(u: ReturnType<typeof userEvent.setup>, phone = '0712 345 678') {
  await u.type(screen.getByLabelText('Phone number'), phone)
  await u.click(screen.getByRole('button', { name: 'Send code' }))
}

async function enterCode(u: ReturnType<typeof userEvent.setup>, code = '123456') {
  await u.type(await screen.findByLabelText('Code from the SMS'), code)
  await u.click(screen.getByRole('button', { name: 'Sign in' }))
}

beforeEach(() => localStorage.clear())

describe('signing in', () => {
  it('takes someone with a farm straight home', async () => {
    const { auth, userEvent: u } = setup()

    await enterPhone(u)
    expect(auth.requestOtp).toHaveBeenCalledWith('0712 345 678')
    expect(await screen.findByText(/We sent a code to 0712 345 678/)).toBeInTheDocument()

    await enterCode(u)

    expect(await screen.findByText('HOME PAGE')).toBeInTheDocument()
    expect(auth.verifyOtp).toHaveBeenCalledWith('0712 345 678', '123456', 'web')
  })

  it('takes a brand new person to set up their farm', async () => {
    const { userEvent: u } = setup({ me: vi.fn(async () => ok({ user, farms: [] })) })

    await enterPhone(u)
    await enterCode(u)

    expect(await screen.findByText('ONBOARDING PAGE')).toBeInTheDocument()
  })

  it('remembers who signed in, so the app opens signed in next time', async () => {
    const { userEvent: u } = setup()

    await enterPhone(u)
    await enterCode(u)
    await screen.findByText('HOME PAGE')

    expect(loadSession()).toMatchObject({
      token: 'tok-1',
      user: { phone: '+254712345678' },
      farms: [{ id: 'f-1', role: 'owner' }],
      farmId: 'f-1',
    })
  })

  it('only lets digits into the code box', async () => {
    const { userEvent: u } = setup()
    await enterPhone(u)

    const code = await screen.findByLabelText('Code from the SMS')
    await u.type(code, '12ab34')
    expect(code).toHaveValue('1234')
  })

  it('can ask for a new code', async () => {
    const { auth, userEvent: u } = setup()
    await enterPhone(u)
    await screen.findByLabelText('Code from the SMS')

    await u.click(screen.getByRole('button', { name: 'Send a new code' }))

    await waitFor(() => expect(auth.requestOtp).toHaveBeenCalledTimes(2))
  })

  it('can go back to change the number', async () => {
    const { userEvent: u } = setup()
    await enterPhone(u)
    await screen.findByLabelText('Code from the SMS')

    await u.click(screen.getByRole('button', { name: 'Use a different number' }))

    expect(screen.getByLabelText('Phone number')).toBeInTheDocument()
  })
})

describe('when the phone number step fails', () => {
  it('asks for a number instead of calling the server with nothing', async () => {
    const { auth, userEvent: u } = setup()
    await u.click(screen.getByRole('button', { name: 'Send code' }))

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Enter a valid Kenyan phone number'))
    expect(auth.requestOtp).not.toHaveBeenCalled()
  })

  it.each([
    ['an invalid number', fail('validation', { status: 422 }), 'Enter a valid Kenyan phone number'],
    ['no connection', fail('offline'), 'No internet connection'],
    ['too many requests', fail('rate_limited', { status: 429 }), 'Too many requests'],
    ['the SMS could not be sent', fail('server', { status: 502 }), 'We could not send the SMS'],
    ['any other server error', fail('server', { status: 500 }), 'Something went wrong'],
  ])('explains %s', async (_label, result, message) => {
    const { userEvent: u } = setup({ requestOtp: vi.fn(async () => result) })

    await enterPhone(u)

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent(message))
    expect(screen.queryByLabelText('Code from the SMS')).not.toBeInTheDocument()
  })
})

describe('when the code step fails', () => {
  it('says a wrong code is wrong, and stays signed out', async () => {
    const { userEvent: u } = setup({
      verifyOtp: vi.fn(async () => fail('unauthorized', { status: 401, body: { error: 'invalid_code' } })),
    })

    await enterPhone(u)
    await enterCode(u)

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('That code is wrong or has expired.'))
    expect(loadSession()).toBeNull()
    expect(screen.queryByText('HOME PAGE')).not.toBeInTheDocument()
  })

  it('tells the person to get a new code after too many wrong ones', async () => {
    const { userEvent: u } = setup({
      verifyOtp: vi.fn(async () => fail('rate_limited', { status: 429, body: { error: 'too_many_attempts' } })),
    })

    await enterPhone(u)
    await enterCode(u)

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('Too many wrong codes. Please send a new code.'))
  })

  it('explains when the connection drops', async () => {
    const { userEvent: u } = setup({ verifyOtp: vi.fn(async () => fail('offline')) })

    await enterPhone(u)
    await enterCode(u)

    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent('No internet connection'))
  })

  it('does not call the server with an empty code', async () => {
    const { auth, userEvent: u } = setup()
    await enterPhone(u)
    await screen.findByLabelText('Code from the SMS')

    await u.click(screen.getByRole('button', { name: 'Sign in' }))

    expect(await screen.findByRole('alert')).toBeInTheDocument()
    expect(auth.verifyOtp).not.toHaveBeenCalled()
  })
})

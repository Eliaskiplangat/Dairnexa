import { useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router-dom'
import { useAuth } from '../auth/AuthContext'
import { chooseFarmId, type FarmSummary } from '../auth/session'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import type { Role } from '../lib/permissions'
import type { ApiFailure } from '../sync/types'

function errorBody(failure: ApiFailure): { error?: string } {
  return failure.reason !== 'offline' && typeof failure.body === 'object' && failure.body !== null
    ? (failure.body as { error?: string })
    : {}
}

export function Login() {
  const { services, signIn, update } = useAuth()
  const { t, language } = useI18n()
  const navigate = useNavigate()

  const [step, setStep] = useState<'phone' | 'code'>('phone')
  const [phone, setPhone] = useState('')
  const [code, setCode] = useState('')
  const [error, setError] = useState<MessageKey | null>(null)
  const [busy, setBusy] = useState(false)

  async function sendCode(event?: FormEvent) {
    event?.preventDefault()
    if (!phone.trim()) return setError('login.invalidPhone')

    setBusy(true)
    setError(null)
    const result = await services.auth.requestOtp(phone.trim())
    setBusy(false)

    if (result.ok) {
      setCode('')
      return setStep('code')
    }

    if (result.reason === 'offline') return setError('error.offline')
    if (result.reason === 'validation') return setError('login.invalidPhone')
    if (result.reason === 'rate_limited') return setError('login.rateLimited')
    if (result.reason === 'server' && result.status === 502) return setError('login.smsFailed')
    setError('error.generic')
  }

  async function verify(event: FormEvent) {
    event.preventDefault()
    if (!code.trim()) return setError('login.wrongCode')

    setBusy(true)
    setError(null)
    const result = await services.auth.verifyOtp(phone.trim(), code.trim(), 'web')

    if (!result.ok) {
      setBusy(false)
      if (result.reason === 'offline') return setError('error.offline')
      if (result.reason === 'rate_limited' || errorBody(result).error === 'too_many_attempts') {
        return setError('login.tooManyAttempts')
      }
      if (result.reason === 'unauthorized') return setError('login.wrongCode')
      return setError('error.generic')
    }

    const { token, user } = result.data
    signIn({ token, user: { id: user.id, phone: user.phone, name: user.name ?? null, language: user.language }, farms: [], farmId: null })

    // Find out which farms this person belongs to before deciding where to go,
    // so someone who already has a farm never sees the setup screen.
    const me = await services.auth.me()
    setBusy(false)

    if (me.ok) {
      const farms: FarmSummary[] = me.data.farms.map((farm) => ({
        id: farm.id,
        name: farm.name,
        location: farm.location ?? null,
        role: farm.role as Role,
      }))
      update((current) => ({ ...current, farms, farmId: chooseFarmId({ farms, farmId: current.farmId }) }))
      navigate(farms.length > 0 ? '/' : '/onboarding', { replace: true })
    } else {
      navigate('/', { replace: true })
    }
  }

  return (
    <main className="auth">
      <h1>{t('app.name')}</h1>
      <h2>{t('login.title')}</h2>

      {step === 'phone' ? (
        <form onSubmit={sendCode} className="card">
          <p className="muted">{t('login.intro')}</p>
          <div className="field">
            <label htmlFor="phone">{t('login.phone')}</label>
            <input
              id="phone"
              type="tel"
              inputMode="tel"
              autoComplete="tel"
              placeholder="0712 345 678"
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              lang={language}
            />
          </div>
          {error && <p role="alert" className="error">{t(error)}</p>}
          <button type="submit" className="btn btn-primary btn-big" disabled={busy}>
            {t('login.sendCode')}
          </button>
        </form>
      ) : (
        <form onSubmit={verify} className="card">
          <p>{t('login.codeSentTo', { phone })}</p>
          <div className="field">
            <label htmlFor="code">{t('login.code')}</label>
            <input
              id="code"
              inputMode="numeric"
              autoComplete="one-time-code"
              maxLength={6}
              placeholder="123456"
              value={code}
              onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))}
            />
          </div>
          {error && <p role="alert" className="error">{t(error)}</p>}
          <button type="submit" className="btn btn-primary btn-big" disabled={busy}>
            {t('login.signIn')}
          </button>
          <div className="row">
            <button type="button" className="btn-link" onClick={() => void sendCode()} disabled={busy}>
              {t('login.newCode')}
            </button>
            <button type="button" className="btn-link" onClick={() => { setStep('phone'); setError(null) }}>
              {t('login.changeNumber')}
            </button>
          </div>
        </form>
      )}
    </main>
  )
}

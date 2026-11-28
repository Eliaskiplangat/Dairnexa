import { useState, type FormEvent } from 'react'
import { Navigate, useNavigate } from 'react-router-dom'
import { useAuth } from '../auth/AuthContext'
import { useI18n, type Language } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import type { Role } from '../lib/permissions'

/** First sign-in: name the farm. Creating a farm needs a connection. */
export function Onboarding() {
  const { session, services, addFarm, updateUser } = useAuth()
  const { t, language, setLanguage } = useI18n()
  const navigate = useNavigate()

  const [name, setName] = useState(session?.user.name ?? '')
  const [farmName, setFarmName] = useState('')
  const [location, setLocation] = useState('')
  const [error, setError] = useState<MessageKey | null>(null)
  const [busy, setBusy] = useState(false)

  if (!session) return <Navigate to="/login" replace />

  async function submit(event: FormEvent) {
    event.preventDefault()
    if (!farmName.trim()) return setError('onboarding.farmNameRequired')

    setBusy(true)
    setError(null)

    const profile = await services.auth.updateProfile({ name: name.trim() || undefined, language })
    if (!profile.ok && profile.reason === 'offline') {
      setBusy(false)
      return setError('error.offline')
    }

    const created = await services.auth.createFarm(farmName.trim(), location.trim())
    setBusy(false)

    if (!created.ok) {
      return setError(created.reason === 'offline' ? 'error.offline' : created.reason === 'validation' ? 'onboarding.farmNameRequired' : 'error.generic')
    }

    const farm = created.data.farm
    if (!farm) return setError('error.generic')

    updateUser({ name: name.trim() || null, language })
    addFarm({ id: farm.id, name: farm.name, location: farm.location ?? null, role: farm.role as Role })
    navigate('/', { replace: true })
  }

  return (
    <main className="auth">
      <h1>{t('onboarding.title')}</h1>
      <p className="muted">{t('onboarding.intro')}</p>

      <form onSubmit={submit} className="card">
        <div className="field">
          <label htmlFor="yourName">{t('onboarding.yourName')}</label>
          <input id="yourName" value={name} onChange={(e) => setName(e.target.value)} autoComplete="name" />
        </div>

        <div className="field">
          <label htmlFor="farmName">{t('onboarding.farmName')}</label>
          <input id="farmName" value={farmName} onChange={(e) => setFarmName(e.target.value)} />
        </div>

        <div className="field">
          <label htmlFor="farmLocation">
            {t('onboarding.farmLocation')} <span className="muted">({t('common.optional')})</span>
          </label>
          <input id="farmLocation" value={location} onChange={(e) => setLocation(e.target.value)} />
        </div>

        <fieldset className="chips">
          <legend>{t('onboarding.language')}</legend>
          {(['en', 'sw'] as Language[]).map((code) => (
            <label key={code} className="chip">
              <input type="radio" name="language" checked={language === code} onChange={() => setLanguage(code)} />
              <span>{code === 'en' ? 'English' : 'Kiswahili'}</span>
            </label>
          ))}
        </fieldset>

        {error && <p role="alert" className="error">{t(error)}</p>}
        <button type="submit" className="btn btn-primary btn-big" disabled={busy}>
          {t('onboarding.create')}
        </button>
      </form>
    </main>
  )
}

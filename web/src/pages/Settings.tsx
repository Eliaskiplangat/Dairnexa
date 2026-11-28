import { useLiveQuery } from 'dexie-react-hooks'
import { useNavigate } from 'react-router-dom'
import { useAuth } from '../auth/AuthContext'
import { discardOutboxItem, failedItems, pendingCount, retryOutboxItem } from '../db/repo'
import { useFarm, useSyncState } from '../farm/FarmContext'
import { useI18n, type Language } from '../i18n'
import type { MessageKey } from '../i18n/messages'

const PROBLEM_CODES = ['validation', 'forbidden', 'unsupported', 'invalid']

export function Settings() {
  const { session, services, setFarm, updateUser, signOut } = useAuth()
  const { farm, db, sync } = useFarm()
  const { t, language, setLanguage } = useI18n()
  const navigate = useNavigate()
  const { status, lastSyncedAt } = useSyncState()

  const waiting = useLiveQuery(() => pendingCount(db), [db]) ?? 0
  const problems = useLiveQuery(() => failedItems(db), [db]) ?? []

  async function chooseLanguage(next: Language) {
    setLanguage(next)
    updateUser({ language: next })
    // Remember the choice on the server too (for the SMS reminders). Not worth failing over.
    await services.auth.updateProfile({ language: next })
  }

  async function leave() {
    if (waiting > 0 && !window.confirm(t('settings.signOutWarning', { n: waiting }))) return
    await signOut()
    navigate('/login', { replace: true })
  }

  return (
    <>
      <h1>{t('settings.title')}</h1>

      <section className="card">
        <h2>{t('settings.language')}</h2>
        <div className="chips">
          {(['en', 'sw'] as Language[]).map((code) => (
            <label key={code} className="chip">
              <input type="radio" name="language" checked={language === code} onChange={() => void chooseLanguage(code)} />
              <span>{code === 'en' ? 'English' : 'Kiswahili'}</span>
            </label>
          ))}
        </div>
      </section>

      <section className="card">
        <h2>{t('settings.sync')}</h2>
        <p>
          {lastSyncedAt ? t('settings.lastSynced', { time: new Date(lastSyncedAt).toLocaleString() }) : t('settings.neverSynced')}
        </p>
        {waiting > 0 && <p>{t('settings.waiting', { n: waiting })}</p>}
        <button type="button" className="btn btn-primary" disabled={status === 'syncing'} onClick={() => void sync.syncNow()}>
          {status === 'syncing' ? t('sync.syncing') : t('settings.syncNow')}
        </button>
      </section>

      {problems.length > 0 && (
        <section className="card card-warn">
          <h2>{t('settings.problems')}</h2>
          <p className="muted">{t('settings.problemsHelp')}</p>
          <ul className="list">
            {problems.map((item) => {
              const code = PROBLEM_CODES.includes(item.failed!.code) ? item.failed!.code : 'unknown'
              const details = Object.entries(item.failed!.errors ?? {}).map(([field, messages]) => `${field}: ${messages.join(', ')}`)
              return (
                <li key={item.seq} className="list-item">
                  <span>
                    <strong>{t(`table.${item.table}` as MessageKey)}</strong>
                    <br />
                    <span className="muted">
                      {t(`problem.${code}` as MessageKey)}
                      {details.length > 0 ? ` (${details.join('; ')})` : ''}
                    </span>
                  </span>
                  <span className="row">
                    <button type="button" className="btn btn-small" onClick={() => void retryOutboxItem(db, item.seq!)}>
                      {t('settings.retry')}
                    </button>
                    <button type="button" className="btn btn-small btn-danger" onClick={() => void discardOutboxItem(db, item.seq!)}>
                      {t('settings.discard')}
                    </button>
                  </span>
                </li>
              )
            })}
          </ul>
        </section>
      )}

      <section className="card">
        <h2>{t('settings.account')}</h2>
        <p>
          {session?.user.name && <strong>{session.user.name}<br /></strong>}
          {t('settings.phone')}: {session?.user.phone}
          <br />
          {t('settings.role')}: {t(`role.${farm.role}`)}
        </p>

        {session && session.farms.length > 1 && (
          <div className="field">
            <label htmlFor="farm">{t('settings.switchFarm')}</label>
            <select id="farm" value={farm.id} onChange={(e) => setFarm(e.target.value)}>
              {session.farms.map((f) => (
                <option key={f.id} value={f.id}>
                  {f.name}
                </option>
              ))}
            </select>
          </div>
        )}

        <button type="button" className="btn btn-danger" onClick={() => void leave()}>
          {t('settings.signOut')}
        </button>
      </section>
    </>
  )
}

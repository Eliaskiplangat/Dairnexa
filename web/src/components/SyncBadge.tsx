import { useLiveQuery } from 'dexie-react-hooks'
import { Link } from 'react-router-dom'
import { useFarm, useSyncState } from '../farm/FarmContext'
import { useI18n } from '../i18n'
import { pendingCount } from '../db/repo'

/** A small always-visible answer to "is my work safe?". */
export function SyncBadge() {
  const { db } = useFarm()
  const { t } = useI18n()
  const { status } = useSyncState()
  const waiting = useLiveQuery(() => pendingCount(db), [db]) ?? 0

  if (status === 'unauthorized') {
    return (
      <Link to="/login" className="badge badge-warn">
        {t('sync.signInAgain')}
      </Link>
    )
  }

  if (status === 'syncing') return <span className="badge">{t('sync.syncing')}</span>
  if (status === 'error') return <span className="badge badge-warn">{t('sync.error')}</span>

  if (status === 'offline') {
    return (
      <span className="badge badge-muted">
        {t('sync.offline')}
        {waiting > 0 ? ` · ${t('sync.waiting', { n: waiting })}` : ''}
      </span>
    )
  }

  return waiting > 0 ? (
    <span className="badge badge-muted">{t('sync.waiting', { n: waiting })}</span>
  ) : (
    <span className="badge badge-ok">✓ {t('sync.synced')}</span>
  )
}

import type { ReactNode } from 'react'
import { useCan } from '../farm/FarmContext'
import { useI18n } from '../i18n'
import type { Permission } from '../lib/permissions'

/** Shows the page only to roles that may use it. The server enforces this too. */
export function RequirePermission({ permission, children }: { permission: Permission; children: ReactNode }) {
  const allowed = useCan(permission)
  const { t } = useI18n()

  if (!allowed) {
    return (
      <section className="card">
        <p>{t('error.noAccess')}</p>
      </section>
    )
  }

  return <>{children}</>
}

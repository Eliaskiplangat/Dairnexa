import { NavLink, Outlet } from 'react-router-dom'
import { useCan, useFarm } from '../farm/FarmContext'
import { useI18n } from '../i18n'
import { SyncBadge } from './SyncBadge'

export function Layout() {
  const { farm } = useFarm()
  const { t } = useI18n()
  const canSeeMilk = useCan('view_milk')
  const canSeeHerd = useCan('view_herd')
  const canSeeMoney = useCan('view_money')
  const canSeeReproduction = useCan('view_reproduction')

  return (
    <div className="app">
      <header className="topbar">
        <strong className="topbar-title">{farm.name}</strong>
        <SyncBadge />
      </header>

      <main className="content">
        <Outlet />
      </main>

      <nav className="nav" aria-label="Main">
        <NavLink to="/" end>
          <span aria-hidden="true">🏠</span>
          {t('nav.home')}
        </NavLink>
        {canSeeMilk && (
          <NavLink to="/milk">
            <span aria-hidden="true">🥛</span>
            {t('nav.milk')}
          </NavLink>
        )}
        {canSeeHerd && (
          <NavLink to="/herd">
            <span aria-hidden="true">🐄</span>
            {t('nav.herd')}
          </NavLink>
        )}
        {canSeeMoney && (
          <NavLink to="/money">
            <span aria-hidden="true">💰</span>
            {t('nav.money')}
          </NavLink>
        )}
        {canSeeReproduction && (
          <NavLink to="/breeding">
            <span aria-hidden="true">🧬</span>
            {t('nav.breeding')}
          </NavLink>
        )}
        <NavLink to="/settings">
          <span aria-hidden="true">⚙️</span>
          {t('nav.settings')}
        </NavLink>
      </nav>
    </div>
  )
}

import { useLiveQuery } from 'dexie-react-hooks'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth/AuthContext'
import { useCan, useFarm } from '../farm/FarmContext'
import { useI18n } from '../i18n'
import { addDays, daysUntil, todayEAT, type MilkSession } from '../lib/dates'
import { formatLitres, sumLitres } from '../lib/litres'

const SESSIONS: MilkSession[] = ['morning', 'midday', 'evening']

export function Home() {
  const { db } = useFarm()
  const { session } = useAuth()
  const { t } = useI18n()
  const canRecord = useCan('record_milk')
  const canSeeMilk = useCan('view_milk')
  const canSeeReminders = useCan('view_reproduction')

  const today = todayEAT()

  const records = useLiveQuery(() => db.milk_records.where('recorded_on').equals(today).toArray(), [db, today])

  const reminders = useLiveQuery(async () => {
    const due = await db.reminders
      .where('due_on')
      .belowOrEqual(addDays(today, 7))
      .filter((reminder) => reminder.status === 'pending')
      .sortBy('due_on')
    const animals = await db.animals.bulkGet(due.map((reminder) => reminder.animal_id))
    return due.map((reminder, index) => ({ reminder, animal: animals[index] }))
  }, [db, today])

  const name = session?.user.name
  const total = sumLitres((records ?? []).map((record) => record.litres))
  const bySession = SESSIONS.map((s) => ({
    session: s,
    litres: sumLitres((records ?? []).filter((r) => r.session === s).map((r) => r.litres)),
    count: (records ?? []).filter((r) => r.session === s).length,
  })).filter((entry) => entry.count > 0)

  return (
    <>
      <h1>{name ? t('home.hello', { name }) : t('home.helloNoName')}</h1>

      {canSeeMilk && (
        <section className="card">
          <h2>{t('home.today')}</h2>
          {records && records.length > 0 ? (
            <>
              <p className="big-number" data-testid="today-total">
                {t('common.litresShort', { n: formatLitres(total) })}
              </p>
              <ul className="chips" aria-label={t('home.today')}>
                {bySession.map((entry) => (
                  <li key={entry.session} className="chip chip-static">
                    {t(`session.${entry.session}`)}: {formatLitres(entry.litres)} L
                  </li>
                ))}
              </ul>
            </>
          ) : (
            <p className="muted">{t('home.noMilkToday')}</p>
          )}
          {canRecord && (
            <Link to="/milk" className="btn btn-primary btn-big">
              {t('home.recordMilk')}
            </Link>
          )}
        </section>
      )}

      {canSeeReminders && (
        <section className="card">
          <h2>{t('home.reminders')}</h2>
          {reminders && reminders.length > 0 ? (
            <ul className="list">
              {reminders.slice(0, 6).map(({ reminder, animal }) => {
                const days = daysUntil(reminder.due_on, today)
                return (
                  <li key={reminder.id} className="list-item">
                    <span>
                      <strong>{t(`reminder.${reminder.kind}`)}</strong>
                      <br />
                      {animal ? [animal.tag, animal.name].filter(Boolean).join(' ') : ''}
                    </span>
                    <span className={days < 0 ? 'tag tag-warn' : 'tag'}>
                      {days === 0 ? t('home.dueToday') : days < 0 ? t('home.overdue', { n: -days }) : t('home.dueIn', { n: days })}
                    </span>
                  </li>
                )
              })}
            </ul>
          ) : (
            <p className="muted">{t('home.nothingDue')}</p>
          )}
        </section>
      )}
    </>
  )
}

import { useLiveQuery } from 'dexie-react-hooks'
import { Link } from 'react-router-dom'
import { useCan, useFarm } from '../farm/FarmContext'
import { useI18n } from '../i18n'

export function Herd() {
  const { db } = useFarm()
  const { t } = useI18n()
  const canEdit = useCan('edit_herd')
  const animals = useLiveQuery(() => db.animals.orderBy('tag').toArray(), [db])

  return (
    <>
      <h1>{t('herd.title')}</h1>

      {canEdit && (
        <Link to="/herd/new" className="btn btn-primary btn-big">
          + {t('herd.add')}
        </Link>
      )}

      {animals === undefined ? (
        <p className="muted">{t('common.loading')}</p>
      ) : animals.length === 0 ? (
        <section className="card">
          <p className="muted">{t('herd.empty')}</p>
        </section>
      ) : (
        <ul className="list card">
          {animals.map((animal) => (
            <li key={animal.id}>
              <Link to={`/herd/${animal.id}`} className="list-item">
                <span>
                  <strong>{animal.tag}</strong> {animal.name}
                  {animal.breed && (
                    <>
                      <br />
                      <span className="muted">{animal.breed}</span>
                    </>
                  )}
                </span>
                <span className={animal.status === 'active' ? 'tag tag-ok' : 'tag'}>{t(`herd.status.${animal.status}`)}</span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </>
  )
}

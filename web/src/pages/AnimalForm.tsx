import { useLiveQuery } from 'dexie-react-hooks'
import { useState, type FormEvent } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useCan, useFarm } from '../farm/FarmContext'
import type { Animal } from '../db/records'
import { removeRecord, saveRecord } from '../db/repo'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import { isIsoDate } from '../lib/dates'
import { newId } from '../lib/uuid'

const STATUSES: Animal['status'][] = ['active', 'dry', 'sold', 'dead']

/** Add a cow (/herd/new) or change one (/herd/:id). */
export function AnimalForm() {
  const { id } = useParams()
  const { db } = useFarm()
  const { t } = useI18n()
  const animals = useLiveQuery(() => db.animals.toArray(), [db])

  // A new cow needs nothing from the list, so the form appears at once.
  if (!id) return <AnimalFields key="new" />

  if (animals === undefined) return <p className="muted">{t('common.loading')}</p>

  const existing = animals.find((a) => a.id === id)
  if (!existing) {
    return (
      <section className="card">
        <p>{t('herd.notFound')}</p>
      </section>
    )
  }

  return <AnimalFields key={existing.id} animal={existing} />
}

function AnimalFields({ animal }: { animal?: Animal }) {
  const { db } = useFarm()
  const { t } = useI18n()
  const navigate = useNavigate()
  const canDelete = useCan('delete_animal')

  const [tag, setTag] = useState(animal?.tag ?? '')
  const [name, setName] = useState(animal?.name ?? '')
  const [breed, setBreed] = useState(animal?.breed ?? '')
  const [dob, setDob] = useState(animal?.date_of_birth ?? '')
  const [status, setStatus] = useState<Animal['status']>(animal?.status ?? 'active')
  const [error, setError] = useState<MessageKey | null>(null)

  async function save(event: FormEvent) {
    event.preventDefault()

    const cleanTag = tag.trim()
    if (!cleanTag) return setError('herd.tagRequired')

    // Checked against the database at the moment of saving, so it is never stale.
    const others = await db.animals.filter((other) => other.id !== animal?.id).toArray()
    if (others.some((other) => other.tag.trim().toLowerCase() === cleanTag.toLowerCase())) return setError('herd.tagTaken')

    const record: Animal = {
      id: animal?.id ?? newId(),
      tag: cleanTag,
      name: name.trim() || null,
      breed: breed.trim() || null,
      date_of_birth: dob && isIsoDate(dob) ? dob : null,
      status,
      dam_id: animal?.dam_id ?? null,
    }

    await saveRecord(db, 'animals', record, animal ? 'update' : 'create')
    navigate('/herd')
  }

  async function remove() {
    if (!animal || !window.confirm(t('herd.deleteConfirm'))) return
    await removeRecord(db, 'animals', animal.id)
    navigate('/herd')
  }

  return (
    <>
      <h1>{animal ? t('herd.editTitle', { tag: animal.tag }) : t('herd.newTitle')}</h1>

      <form className="card" onSubmit={save} noValidate>
        <div className="field">
          <label htmlFor="tag">{t('herd.tag')}</label>
          <input id="tag" value={tag} onChange={(e) => setTag(e.target.value)} autoComplete="off" />
        </div>

        <div className="field">
          <label htmlFor="name">
            {t('herd.name')} <span className="muted">({t('common.optional')})</span>
          </label>
          <input id="name" value={name} onChange={(e) => setName(e.target.value)} autoComplete="off" />
        </div>

        <div className="field">
          <label htmlFor="breed">
            {t('herd.breed')} <span className="muted">({t('common.optional')})</span>
          </label>
          <input id="breed" value={breed} onChange={(e) => setBreed(e.target.value)} autoComplete="off" />
        </div>

        <div className="field">
          <label htmlFor="dob">
            {t('herd.dob')} <span className="muted">({t('common.optional')})</span>
          </label>
          <input id="dob" type="date" value={dob} onChange={(e) => setDob(e.target.value)} />
        </div>

        <div className="field">
          <label htmlFor="status">{t('herd.status')}</label>
          <select id="status" value={status} onChange={(e) => setStatus(e.target.value as Animal['status'])}>
            {STATUSES.map((s) => (
              <option key={s} value={s}>
                {t(`herd.status.${s}`)}
              </option>
            ))}
          </select>
        </div>

        {error && <p role="alert" className="error">{t(error)}</p>}

        <button type="submit" className="btn btn-primary btn-big">
          {t('common.save')}
        </button>

        <div className="row">
          {animal && canDelete && (
            <button type="button" className="btn btn-danger" onClick={() => void remove()}>
              {t('common.delete')}
            </button>
          )}
          <button type="button" className="btn" onClick={() => navigate('/herd')}>
            {t('common.cancel')}
          </button>
        </div>
      </form>
    </>
  )
}

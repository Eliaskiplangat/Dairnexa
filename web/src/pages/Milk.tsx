import { useLiveQuery } from 'dexie-react-hooks'
import { useEffect, useRef, useState, type FormEvent } from 'react'
import { useCan, useFarm } from '../farm/FarmContext'
import type { MilkRecord } from '../db/records'
import { removeRecord, saveRecord } from '../db/repo'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import { defaultSession, formatDay, todayEAT, type MilkSession } from '../lib/dates'
import { formatLitres, parseLitres, sumLitres } from '../lib/litres'
import { newId } from '../lib/uuid'

const SESSIONS: MilkSession[] = ['morning', 'midday', 'evening']

/**
 * The screen used twice a day, so it is built to be fast: whole herd by default, the
 * milking guessed from the time, one number to type. A save is instant and works offline.
 */
export function Milk() {
  const { db } = useFarm()
  const { t, language } = useI18n()
  const canRecord = useCan('record_milk')
  const canDelete = useCan('delete_milk')

  const today = todayEAT()
  const [date, setDate] = useState(today)
  const [session, setSession] = useState<MilkSession>(() => defaultSession())
  const [mode, setMode] = useState<'herd' | 'cow'>('herd')
  const [cowId, setCowId] = useState('')
  const [litres, setLitres] = useState('')
  const [error, setError] = useState<MessageKey | null>(null)
  const [saved, setSaved] = useState<string | null>(null)
  const [editing, setEditing] = useState<MilkRecord | null>(null)
  const litresInput = useRef<HTMLInputElement>(null)

  const cows = useLiveQuery(
    () => db.animals.filter((a) => a.status === 'active' || a.status === 'dry').sortBy('tag'),
    [db],
  )
  const records = useLiveQuery(
    () => db.milk_records.where('recorded_on').equals(date).toArray(),
    [db, date],
  )
  const allAnimals = useLiveQuery(() => db.animals.toArray(), [db])

  // Keep the cursor ready for the next entry.
  useEffect(() => {
    litresInput.current?.focus()
  }, [])

  const animalLabel = (id: string | null) => {
    if (!id) return t('milk.wholeHerd')
    const animal = allAnimals?.find((a) => a.id === id)
    return animal ? [animal.tag, animal.name].filter(Boolean).join(' ') : '…'
  }

  async function save(event: FormEvent) {
    event.preventDefault()
    setSaved(null)

    const parsed = parseLitres(litres)
    if (parsed === null) return setError('milk.invalidLitres')
    if (mode === 'cow' && !cowId) return setError('milk.chooseCow')

    setError(null)
    const record: MilkRecord = {
      id: newId(),
      animal_id: mode === 'cow' ? cowId : null,
      recorded_on: date,
      session,
      litres: parsed,
      notes: null,
    }
    await saveRecord(db, 'milk_records', record, 'create')

    setSaved(parsed)
    setLitres('')

    // Going down the line of cows: move on to the next one.
    if (mode === 'cow' && cows) {
      const index = cows.findIndex((cow) => cow.id === cowId)
      const next = cows[index + 1]
      if (next) setCowId(next.id)
    }
    litresInput.current?.focus()
  }

  async function saveEdit(event: FormEvent) {
    event.preventDefault()
    if (!editing) return
    const parsed = parseLitres(litres)
    if (parsed === null) return setError('milk.invalidLitres')

    await saveRecord(db, 'milk_records', { ...editing, litres: parsed }, 'update')
    setEditing(null)
    setLitres('')
    setError(null)
  }

  async function remove(record: MilkRecord) {
    if (!window.confirm(t('milk.deleteConfirm'))) return
    await removeRecord(db, 'milk_records', record.id)
    setEditing(null)
  }

  const total = sumLitres((records ?? []).map((r) => r.litres))
  const ordered = [...(records ?? [])].sort(
    (a, b) => SESSIONS.indexOf(a.session) - SESSIONS.indexOf(b.session),
  )

  return (
    <>
      <h1>{t('milk.title')}</h1>

      {canRecord && !editing && (
        <form className="card" onSubmit={save} noValidate>
          <div className="field">
            <label htmlFor="date">{t('milk.date')}</label>
            <input id="date" type="date" value={date} max={today} onChange={(e) => e.target.value && setDate(e.target.value)} />
          </div>

          <fieldset className="chips">
            <legend>{t('milk.session')}</legend>
            {SESSIONS.map((s) => (
              <label key={s} className="chip">
                <input type="radio" name="session" checked={session === s} onChange={() => setSession(s)} />
                <span>{t(`session.${s}`)}</span>
              </label>
            ))}
          </fieldset>

          <fieldset className="chips">
            <legend className="sr-only">{t('milk.wholeHerd')} / {t('milk.byCow')}</legend>
            <label className="chip">
              <input type="radio" name="mode" checked={mode === 'herd'} onChange={() => setMode('herd')} />
              <span>{t('milk.wholeHerd')}</span>
            </label>
            <label className="chip">
              <input type="radio" name="mode" checked={mode === 'cow'} onChange={() => setMode('cow')} />
              <span>{t('milk.byCow')}</span>
            </label>
          </fieldset>

          {mode === 'cow' && (
            <div className="field">
              <label htmlFor="cow">{t('milk.cow')}</label>
              {cows && cows.length === 0 ? (
                <p className="muted">{t('milk.noCows')}</p>
              ) : (
                <select id="cow" value={cowId} onChange={(e) => setCowId(e.target.value)}>
                  <option value="">{t('milk.pickCow')}</option>
                  {cows?.map((cow) => (
                    <option key={cow.id} value={cow.id}>
                      {[cow.tag, cow.name].filter(Boolean).join(' ')}
                    </option>
                  ))}
                </select>
              )}
            </div>
          )}

          <div className="field">
            <label htmlFor="litres">{t('milk.litres')}</label>
            <input
              id="litres"
              ref={litresInput}
              className="input-big"
              inputMode="decimal"
              autoComplete="off"
              placeholder={t('milk.litresHint')}
              value={litres}
              onChange={(e) => {
                setLitres(e.target.value)
                setSaved(null)
              }}
            />
          </div>

          {error && <p role="alert" className="error">{t(error)}</p>}
          {saved && <p role="status" className="toast">✓ {t('milk.saved', { litres: formatLitres(saved) })}</p>}

          <button type="submit" className="btn btn-primary btn-big">
            {t('common.save')}
          </button>
        </form>
      )}

      {editing && (
        <form className="card" onSubmit={saveEdit} role="dialog" aria-label={t('milk.editRecord')}>
          <h2>{t('milk.editRecord')}</h2>
          <p className="muted">
            {t(`session.${editing.session}`)} · {animalLabel(editing.animal_id)}
          </p>
          <div className="field">
            <label htmlFor="edit-litres">{t('milk.litres')}</label>
            <input
              id="edit-litres"
              className="input-big"
              inputMode="decimal"
              autoComplete="off"
              value={litres}
              onChange={(e) => setLitres(e.target.value)}
              autoFocus
            />
          </div>
          {error && <p role="alert" className="error">{t(error)}</p>}
          <button type="submit" className="btn btn-primary btn-big">{t('common.save')}</button>
          <div className="row">
            {canDelete && (
              <button type="button" className="btn btn-danger" onClick={() => void remove(editing)}>
                {t('common.delete')}
              </button>
            )}
            <button type="button" className="btn" onClick={() => { setEditing(null); setLitres(''); setError(null) }}>
              {t('common.cancel')}
            </button>
          </div>
        </form>
      )}

      <section className="card">
        <h2>{t('milk.records')}</h2>
        <p className="muted">{formatDay(date, language)}</p>
        {ordered.length > 0 ? (
          <>
            <p className="big-number" data-testid="day-total">{t('milk.total', { litres: formatLitres(total) })}</p>
            <ul className="list">
              {ordered.map((record) => (
                <li key={record.id} className="list-item">
                  <span>
                    <strong>{formatLitres(record.litres)} L</strong>
                    <br />
                    <span className="muted">
                      {t(`session.${record.session}`)} · {animalLabel(record.animal_id)}
                    </span>
                  </span>
                  {canRecord && (
                    <button
                      type="button"
                      className="btn btn-small"
                      onClick={() => {
                        setEditing(record)
                        setLitres(formatLitres(record.litres))
                        setError(null)
                      }}
                    >
                      {t('common.edit')}
                    </button>
                  )}
                </li>
              ))}
            </ul>
          </>
        ) : (
          <p className="muted">{t('milk.empty')}</p>
        )}
      </section>
    </>
  )
}

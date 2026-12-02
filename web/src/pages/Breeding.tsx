import { useLiveQuery } from 'dexie-react-hooks'
import { useState, type FormEvent } from 'react'
import { useCan, useFarm } from '../farm/FarmContext'
import { saveRecord } from '../db/repo'
import type { Calving, HeatEvent, Insemination, PregnancyCheck } from '../db/records'
import { useI18n } from '../i18n'
import { todayEAT } from '../lib/dates'
import { newId } from '../lib/uuid'

type EventKind = 'heat' | 'insemination' | 'pregnancy' | 'calving'

export function Breeding() {
  const { db } = useFarm()
  const { t } = useI18n()
  const canRecord = useCan('record_reproduction')
  const animals = useLiveQuery(() => db.animals.where('status').notEqual('sold').and((a) => a.status !== 'dead').toArray(), [db])
  const inseminations = useLiveQuery(() => db.inseminations.toArray(), [db])
  const [kind, setKind] = useState<EventKind>('heat')

  const [cowId, setCowId] = useState('')
  const [date, setDate] = useState(todayEAT())
  const [notes, setNotes] = useState('')
  const [method, setMethod] = useState<Insemination['method']>('ai')
  const [sire, setSire] = useState('')
  const [technician, setTechnician] = useState('')
  const [inseminationId, setInseminationId] = useState('')
  const [pregnancyResult, setPregnancyResult] = useState<PregnancyCheck['result']>('pregnant')
  const [checkMethod, setCheckMethod] = useState<NonNullable<PregnancyCheck['method']>>('palpation')
  const [outcome, setOutcome] = useState<Calving['outcome']>('live')
  const [calfSex, setCalfSex] = useState<NonNullable<Calving['calf_sex']>>('female')
  const [error, setError] = useState<string | null>(null)
  const [saved, setSaved] = useState(false)

  async function save(event: FormEvent) {
    event.preventDefault()
    setError(null)
    setSaved(false)

    if (kind === 'pregnancy') {
      const chosen = (inseminations ?? []).find((item) => item.id === inseminationId)
      if (!chosen) return setError(t('breeding.chooseInsemination'))
      const record: PregnancyCheck = {
        id: newId(), animal_id: chosen.animal_id, insemination_id: chosen.id,
        checked_on: date, result: pregnancyResult, method: checkMethod,
      }
      await saveRecord(db, 'pregnancy_checks', record, 'create')
    } else {
      if (!cowId) return setError(t('breeding.chooseCow'))
      if (kind === 'heat') {
        const record: HeatEvent = { id: newId(), animal_id: cowId, observed_on: date, notes: notes.trim() || null }
        await saveRecord(db, 'heat_events', record, 'create')
      } else if (kind === 'insemination') {
        const record: Insemination = {
          id: newId(), animal_id: cowId, inseminated_on: date, method,
          sire: sire.trim() || null, technician: technician.trim() || null, notes: notes.trim() || null,
        }
        await saveRecord(db, 'inseminations', record, 'create')
      } else {
        const record: Calving = {
          id: newId(), animal_id: cowId, insemination_id: inseminationId || null,
          calf_id: null, calved_on: date, outcome, calf_sex: calfSex, notes: notes.trim() || null,
        }
        await saveRecord(db, 'calvings', record, 'create')
      }
    }

    setNotes('')
    setSaved(true)
  }

  const recent = (useLiveQuery(async () => {
    const [heats, bred, checks, calvings] = await Promise.all([
      db.heat_events.toArray(), db.inseminations.toArray(), db.pregnancy_checks.toArray(), db.calvings.toArray(),
    ])
    return [
      ...heats.map((r) => ({ id: r.id, date: r.observed_on, kind: 'heat' as EventKind, animal_id: r.animal_id })),
      ...bred.map((r) => ({ id: r.id, date: r.inseminated_on, kind: 'insemination' as EventKind, animal_id: r.animal_id })),
      ...checks.map((r) => ({ id: r.id, date: r.checked_on, kind: 'pregnancy' as EventKind, animal_id: r.animal_id })),
      ...calvings.map((r) => ({ id: r.id, date: r.calved_on, kind: 'calving' as EventKind, animal_id: r.animal_id })),
    ].sort((a, b) => b.date.localeCompare(a.date)).slice(0, 8)
  }, [db])) ?? []

  return (
    <>
      <h1>{t('breeding.title')}</h1>

      {canRecord && (
        <form className="card" onSubmit={save} noValidate>
          <div className="field">
            <label htmlFor="breeding-kind">{t('breeding.event')}</label>
            <select id="breeding-kind" value={kind} onChange={(e) => { setKind(e.target.value as EventKind); setSaved(false) }}>
              <option value="heat">{t('breeding.heat')}</option>
              <option value="insemination">{t('breeding.insemination')}</option>
              <option value="pregnancy">{t('breeding.pregnancyCheck')}</option>
              <option value="calving">{t('breeding.calving')}</option>
            </select>
          </div>

          {kind !== 'pregnancy' ? (
            <div className="field">
              <label htmlFor="breeding-cow">{t('breeding.cow')}</label>
              <select id="breeding-cow" value={cowId} onChange={(e) => setCowId(e.target.value)}>
                <option value="">{t('breeding.chooseCow')}</option>
                {(animals ?? []).map((animal) => <option key={animal.id} value={animal.id}>{animal.tag}{animal.name ? ` — ${animal.name}` : ''}</option>)}
              </select>
            </div>
          ) : (
            <div className="field">
              <label htmlFor="breeding-insemination">{t('breeding.insemination')}</label>
              <select id="breeding-insemination" value={inseminationId} onChange={(e) => setInseminationId(e.target.value)}>
                <option value="">{t('breeding.chooseInsemination')}</option>
                {(inseminations ?? []).map((item) => {
                  const animal = (animals ?? []).find((a) => a.id === item.animal_id)
                  return <option key={item.id} value={item.id}>{animal?.tag ?? t('breeding.cow')} — {item.inseminated_on}</option>
                })}
              </select>
            </div>
          )}

          {kind === 'calving' && (
            <div className="field">
              <label htmlFor="breeding-insemination-link">{t('breeding.inseminationOptional')}</label>
              <select id="breeding-insemination-link" value={inseminationId} onChange={(e) => setInseminationId(e.target.value)}>
                <option value="">{t('common.none')}</option>
                {(inseminations ?? []).filter((item) => item.animal_id === cowId).map((item) => <option key={item.id} value={item.id}>{item.inseminated_on} — {item.method}</option>)}
              </select>
            </div>
          )}

          <div className="field">
            <label htmlFor="breeding-date">{t('breeding.date')}</label>
            <input id="breeding-date" type="date" value={date} onChange={(e) => setDate(e.target.value)} />
          </div>

          {kind === 'insemination' && (
            <>
              <div className="field"><label htmlFor="breeding-method">{t('breeding.method')}</label><select id="breeding-method" value={method} onChange={(e) => setMethod(e.target.value as Insemination['method'])}><option value="ai">{t('breeding.method.ai')}</option><option value="bull">{t('breeding.method.bull')}</option></select></div>
              <div className="field"><label htmlFor="breeding-sire">{t('breeding.sire')}</label><input id="breeding-sire" value={sire} onChange={(e) => setSire(e.target.value)} /></div>
              <div className="field"><label htmlFor="breeding-technician">{t('breeding.technician')}</label><input id="breeding-technician" value={technician} onChange={(e) => setTechnician(e.target.value)} /></div>
            </>
          )}

          {kind === 'pregnancy' && (
            <>
              <div className="field"><label htmlFor="breeding-result">{t('breeding.result')}</label><select id="breeding-result" value={pregnancyResult} onChange={(e) => setPregnancyResult(e.target.value as PregnancyCheck['result'])}><option value="pregnant">{t('breeding.pregnant')}</option><option value="not_pregnant">{t('breeding.notPregnant')}</option></select></div>
              <div className="field"><label htmlFor="breeding-check-method">{t('breeding.checkMethod')}</label><select id="breeding-check-method" value={checkMethod} onChange={(e) => setCheckMethod(e.target.value as NonNullable<PregnancyCheck['method']>)}><option value="palpation">{t('breeding.check.palpation')}</option><option value="ultrasound">{t('breeding.check.ultrasound')}</option><option value="other">{t('breeding.check.other')}</option></select></div>
            </>
          )}

          {kind === 'calving' && (
            <>
              <div className="field"><label htmlFor="breeding-outcome">{t('breeding.outcome')}</label><select id="breeding-outcome" value={outcome} onChange={(e) => setOutcome(e.target.value as Calving['outcome'])}><option value="live">{t('breeding.outcome.live')}</option><option value="stillborn">{t('breeding.outcome.stillborn')}</option><option value="died">{t('breeding.outcome.died')}</option></select></div>
              {outcome === 'live' && <div className="field"><label htmlFor="breeding-calf-sex">{t('breeding.calfSex')}</label><select id="breeding-calf-sex" value={calfSex} onChange={(e) => setCalfSex(e.target.value as NonNullable<Calving['calf_sex']>)}><option value="female">{t('breeding.calf.female')}</option><option value="male">{t('breeding.calf.male')}</option></select></div>}
            </>
          )}

          {kind !== 'pregnancy' && (
            <div className="field"><label htmlFor="breeding-notes">{t('breeding.notes')}</label><input id="breeding-notes" value={notes} onChange={(e) => setNotes(e.target.value)} /></div>
          )}

          {error && <p role="alert" className="error">{error}</p>}
          {saved && <p role="status" className="muted" data-testid="breeding-saved">{t('breeding.saved')}</p>}

          <button type="submit" className="btn btn-primary btn-big">{t('common.save')}</button>
        </form>
      )}

      <section className="card">
        <h2>{t('breeding.recent')}</h2>
        {recent.length > 0 ? (
          <ul className="list">
            {recent.map((item) => {
              const animal = (animals ?? []).find((a) => a.id === item.animal_id)
              return <li key={item.id} className="list-item"><span><strong>{t(`breeding.${item.kind}` as 'breeding.heat')}</strong><br /><span className="muted">{animal?.tag ?? t('breeding.cow')}</span></span><span className="tag">{item.date}</span></li>
            })}
          </ul>
        ) : <p className="muted">{t('breeding.empty')}</p>}
      </section>
    </>
  )
}

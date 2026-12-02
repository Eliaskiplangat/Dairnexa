import { useEffect, useState, type FormEvent } from 'react'
import { useAuth } from '../auth/AuthContext'
import { MonthPicker, useMonth } from '../components/MonthPicker'
import { useCan, useFarm } from '../farm/FarmContext'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import { formatKes, parseKes } from '../lib/money'
import type { BudgetReport } from '../api/budgetApi'

const CATEGORIES = ['feed', 'vet', 'labour', 'transport', 'other'] as const

type Category = (typeof CATEGORIES)[number]

export function Budgets() {
  const { services } = useAuth()
  const { farm } = useFarm()
  const { t } = useI18n()
  const canManage = useCan('manage_money')
  const [month, setMonth] = useMonth()
  const [values, setValues] = useState<Record<Category, string>>({ feed: '', vet: '', labour: '', transport: '', other: '' })
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState<string | null>(null)
  const [saved, setSaved] = useState(false)
  const [report, setReport] = useState<BudgetReport | null>(null)

  useEffect(() => {
    let cancelled = false
    setLoading(true)
    setError(null)

    if (!services.budget) {
      setLoading(false)
      setError(t('budgets.unavailable'))
      return
    }

    void services.budget.get(farm.id, month).then((result) => {
      if (cancelled) return
      setLoading(false)
      if (!result.ok) {
        setError(result.reason === 'offline' ? t('error.offline') : t('error.generic'))
        return
      }

      const next = { feed: '', vet: '', labour: '', transport: '', other: '' }
      for (const line of result.data.categories) {
        if (line.planned_cents > 0) next[line.category as Category] = (line.planned_cents / 100).toFixed(2)
      }
      setValues(next)
      setReport(result.data)
    })

    return () => { cancelled = true }
  }, [farm.id, month, services.budget, t])

  async function save(event: FormEvent) {
    event.preventDefault()
    if (!services.budget) return setError(t('budgets.unavailable'))

    setError(null)
    setSaved(false)

    for (const category of CATEGORIES) {
      const cents = parseKes(values[category].trim())
      if (values[category].trim() && cents === null) return setError(t('budgets.invalidAmount'))
    }

    for (const category of CATEGORIES) {
      const cents = values[category].trim() ? parseKes(values[category].trim())! : 0
      const result = await services.budget.set(farm.id, month, category, cents)
      if (!result.ok) return setError(result.reason === 'offline' ? t('error.offline') : t('error.generic'))
    }

    setSaved(true)
  }

  return (
    <>
      <h1>{t('budgets.title')}</h1>
      <MonthPicker month={month} onChange={setMonth} />

      {loading ? (
        <p className="muted">{t('common.loading')}</p>
      ) : (
        <form className="card" onSubmit={save} noValidate>
          {CATEGORIES.map((category) => (
            <div className="field" key={category}>
              <label htmlFor={`budget-${category}`}>{t(`expense.${category}` as MessageKey)}</label>
              <input
                id={`budget-${category}`}
                inputMode="decimal"
                value={values[category]}
                disabled={!canManage}
                onChange={(event) => setValues((current) => ({ ...current, [category]: event.target.value }))}
                placeholder="0.00"
              />
            </div>
          ))}

          {error && <p role="alert" className="error">{error}</p>}
          {saved && <p role="status" className="muted" data-testid="budgets-saved">{t('budgets.saved')}</p>}

          {canManage && <button type="submit" className="btn btn-primary btn-big">{t('common.save')}</button>}
        </form>
      )}

      {!loading && !error && report && (
        <section className="card">
          <h2>{t('budgets.actual')}</h2>
          <ul className="list">
            {CATEGORIES.map((category) => {
              const line = report.categories.find((item) => item.category === category)
              return (
                <li className="list-item" key={category}>
                  <span>
                    <strong>{t(`expense.${category}` as MessageKey)}</strong>
                    <br />
                    <span className="muted">
                      {t('budgets.remaining', { amount: formatKes(line?.remaining_cents ?? 0) })}
                    </span>
                  </span>
                  <span>
                    {formatKes(line?.actual_cents ?? 0)} / {formatKes(line?.planned_cents ?? 0)}
                  </span>
                </li>
              )
            })}
          </ul>
        </section>
      )}
    </>
  )
}

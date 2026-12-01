import { useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router-dom'
import { useFarm } from '../farm/FarmContext'
import type { Expense, ExpenseCategory } from '../db/records'
import { saveRecord } from '../db/repo'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import { todayEAT } from '../lib/dates'
import { parseQuantity } from '../lib/litres'
import { parseKes } from '../lib/money'
import { EXPENSE_CATEGORIES } from '../lib/report'
import { newId } from '../lib/uuid'

const UNITS = ['kg', 'bag', 'bale'] as const

/** KES 10 million: far beyond any real farm purchase, so anything above is a typing slip. */
const MAX_AMOUNT_CENTS = 1_000_000_000

/** Feed is the biggest cost on a dairy farm, so a feed purchase records what was bought too. */
export function ExpenseForm() {
  const { db } = useFarm()
  const { t } = useI18n()
  const navigate = useNavigate()
  const today = todayEAT()

  const [date, setDate] = useState(today)
  const [category, setCategory] = useState<ExpenseCategory>('feed')
  const [amount, setAmount] = useState('')
  const [description, setDescription] = useState('')
  const [item, setItem] = useState('')
  const [quantity, setQuantity] = useState('')
  const [unit, setUnit] = useState<(typeof UNITS)[number]>('kg')
  const [error, setError] = useState<MessageKey | null>(null)

  async function save(event: FormEvent) {
    event.preventDefault()

    const cents = parseKes(amount)
    if (cents === null || cents <= 0 || cents > MAX_AMOUNT_CENTS) return setError('expenses.invalidAmount')

    let parsedQuantity: string | null = null
    if (category === 'feed' && quantity.trim()) {
      parsedQuantity = parseQuantity(quantity)
      if (parsedQuantity === null) return setError('expenses.invalidQuantity')
    }

    const isFeed = category === 'feed'
    const expense: Expense = {
      id: newId(),
      category,
      spent_on: date,
      amount_cents: cents,
      description: description.trim() || null,
      item: isFeed ? item.trim() || null : null,
      quantity: parsedQuantity,
      unit: parsedQuantity ? unit : null,
    }

    await saveRecord(db, 'expenses', expense, 'create')
    navigate('/money/expenses')
  }

  return (
    <>
      <h1>{t('expenses.new')}</h1>

      <form className="card" onSubmit={save} noValidate>
        <fieldset className="chips">
          <legend>{t('expenses.category')}</legend>
          {EXPENSE_CATEGORIES.map((c) => (
            <label key={c} className="chip">
              <input type="radio" name="category" checked={category === c} onChange={() => setCategory(c)} />
              <span>{t(`expense.${c}`)}</span>
            </label>
          ))}
        </fieldset>

        <div className="field">
          <label htmlFor="amount">{t('expenses.amount')}</label>
          <input id="amount" className="input-big" inputMode="decimal" autoComplete="off" value={amount} onChange={(e) => setAmount(e.target.value)} />
        </div>

        {category === 'feed' && (
          <>
            <div className="field">
              <label htmlFor="item">
                {t('expenses.item')} <span className="muted">({t('common.optional')})</span>
              </label>
              <input id="item" placeholder={t('expenses.itemHint')} value={item} onChange={(e) => setItem(e.target.value)} autoComplete="off" />
            </div>

            <div className="field">
              <label htmlFor="quantity">
                {t('expenses.quantity')} <span className="muted">({t('common.optional')})</span>
              </label>
              <input id="quantity" inputMode="decimal" autoComplete="off" value={quantity} onChange={(e) => setQuantity(e.target.value)} />
            </div>

            <div className="field">
              <label htmlFor="unit">{t('expenses.unit')}</label>
              <select id="unit" value={unit} onChange={(e) => setUnit(e.target.value as (typeof UNITS)[number])}>
                {UNITS.map((u) => (
                  <option key={u} value={u}>
                    {t(`expenses.unit.${u}`)}
                  </option>
                ))}
              </select>
            </div>
          </>
        )}

        <div className="field">
          <label htmlFor="description">
            {t('expenses.description')} <span className="muted">({t('common.optional')})</span>
          </label>
          <input id="description" value={description} onChange={(e) => setDescription(e.target.value)} autoComplete="off" />
        </div>

        <div className="field">
          <label htmlFor="spent-on">{t('expenses.date')}</label>
          <input id="spent-on" type="date" value={date} max={today} onChange={(e) => e.target.value && setDate(e.target.value)} />
        </div>

        {error && <p role="alert" className="error">{t(error)}</p>}

        <button type="submit" className="btn btn-primary btn-big">
          {t('common.save')}
        </button>
        <button type="button" className="btn btn-big" onClick={() => navigate('/money/expenses')}>
          {t('common.cancel')}
        </button>
      </form>
    </>
  )
}

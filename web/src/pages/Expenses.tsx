import { useLiveQuery } from 'dexie-react-hooks'
import { Link } from 'react-router-dom'
import { MonthPicker, useMonth } from '../components/MonthPicker'
import { useCan, useFarm } from '../farm/FarmContext'
import type { Expense } from '../db/records'
import { removeRecord } from '../db/repo'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import { formatDay } from '../lib/dates'
import { formatLitres } from '../lib/litres'
import { formatKes } from '../lib/money'
import { monthRange } from '../lib/months'
import { EXPENSE_CATEGORIES } from '../lib/report'

export function Expenses() {
  const { db } = useFarm()
  const { t, language } = useI18n()
  const canManage = useCan('manage_money')
  const [month, setMonth] = useMonth()

  const expenses = useLiveQuery(async () => {
    const { from, to } = monthRange(month)
    const found = await db.expenses.where('spent_on').between(from, to, true, true).toArray()
    return found.sort((a, b) => b.spent_on.localeCompare(a.spent_on))
  }, [db, month])

  async function remove(expense: Expense) {
    if (!window.confirm(t('expenses.deleteConfirm'))) return
    await removeRecord(db, 'expenses', expense.id)
  }

  const total = (expenses ?? []).reduce((sum, expense) => sum + expense.amount_cents, 0)
  const byCategory = EXPENSE_CATEGORIES.map((category) => ({
    category,
    cents: (expenses ?? []).filter((expense) => expense.category === category).reduce((sum, expense) => sum + expense.amount_cents, 0),
  })).filter((entry) => entry.cents > 0)

  const detail = (expense: Expense) => {
    const parts = [formatDay(expense.spent_on, language), t(`expense.${expense.category}` as MessageKey)]
    if (expense.item) {
      const quantity = expense.quantity ? ` ${formatLitres(expense.quantity)}${expense.unit ? ` ${t(`expenses.unit.${expense.unit}` as MessageKey)}` : ''}` : ''
      parts.push(`${expense.item}${quantity}`)
    } else if (expense.description) {
      parts.push(expense.description)
    }
    return parts.join(' · ')
  }

  return (
    <>
      <h1>{t('expenses.title')}</h1>
      <MonthPicker month={month} onChange={setMonth} />

      {canManage && (
        <Link to="/money/expenses/new" className="btn btn-primary btn-big">
          + {t('expenses.new')}
        </Link>
      )}

      {expenses && expenses.length > 0 ? (
        <>
          <p className="big-number" data-testid="expenses-total">{t('expenses.monthTotal', { amount: formatKes(total) })}</p>

          <ul className="chips" aria-label={t('money.byCategory')}>
            {byCategory.map((entry) => (
              <li key={entry.category} className="chip chip-static">
                {t(`expense.${entry.category}`)}: {formatKes(entry.cents)}
              </li>
            ))}
          </ul>

          <ul className="list card">
            {expenses.map((expense) => (
              <li key={expense.id} className="list-item">
                <span>
                  <strong>{formatKes(expense.amount_cents)}</strong>
                  <br />
                  <span className="muted">{detail(expense)}</span>
                </span>
                {canManage && (
                  <button type="button" className="btn btn-small btn-danger" onClick={() => void remove(expense)}>
                    {t('common.delete')}
                  </button>
                )}
              </li>
            ))}
          </ul>
          {canManage && <p className="muted">{t('expenses.correctHint')}</p>}
        </>
      ) : (
        expenses && (
          <section className="card">
            <p className="muted">{t('expenses.empty')}</p>
          </section>
        )
      )}
    </>
  )
}

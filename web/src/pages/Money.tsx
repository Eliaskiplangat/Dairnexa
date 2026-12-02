import { useLiveQuery } from 'dexie-react-hooks'
import { Link } from 'react-router-dom'
import { MonthPicker, useMonth } from '../components/MonthPicker'
import { useCan, useFarm } from '../farm/FarmContext'
import { useI18n } from '../i18n'
import { formatLitres } from '../lib/litres'
import { formatKes } from '../lib/money'
import { EXPENSE_CATEGORIES, loadReport } from '../lib/report'

/** The month at a glance: is the farm making money? Worked out on the phone, so it works offline. */
export function Money() {
  const { db } = useFarm()
  const { t } = useI18n()
  const canManage = useCan('manage_money')
  const [month, setMonth] = useMonth()

  const report = useLiveQuery(() => loadReport(db, month), [db, month])

  return (
    <>
      <h1>{t('money.title')}</h1>
      <MonthPicker month={month} onChange={setMonth} />

      {report && (
        <>
          <section className="card">
            <h2>{report.profitCents >= 0 ? t('money.profit') : t('money.loss')}</h2>
            <p className={report.profitCents >= 0 ? 'big-number' : 'big-number big-number-loss'} data-testid="profit">
              {formatKes(report.profitCents)}
            </p>

            <dl className="stats">
              <div>
                <dt>{t('money.income')}</dt>
                <dd data-testid="income">{formatKes(report.incomeCents)}</dd>
              </div>
              <div>
                <dt>{t('money.expenses')}</dt>
                <dd data-testid="expenses">{formatKes(report.expensesCents)}</dd>
              </div>
              <div>
                <dt>{t('money.litresProduced')}</dt>
                <dd data-testid="produced">{t('common.litresShort', { n: formatLitres(report.litresProduced) })}</dd>
              </div>
              <div>
                <dt>{t('money.litresSold')}</dt>
                <dd data-testid="sold">{t('common.litresShort', { n: formatLitres(report.litresSold) })}</dd>
              </div>
              <div>
                <dt>{t('money.feedCost')}</dt>
                <dd data-testid="feed">{formatKes(report.feedCostCents)}</dd>
              </div>
              {report.feedCostPerLitreCents !== null && (
                <div>
                  <dt>{t('money.feedPerLitre')}</dt>
                  <dd data-testid="feed-per-litre">{formatKes(report.feedCostPerLitreCents)}</dd>
                </div>
              )}
            </dl>
          </section>

          {report.outstandingCents > 0 && (
            <section className="card card-warn">
              <h2>{t('money.owed')}</h2>
              <p className="big-number" data-testid="owed">{formatKes(report.outstandingCents)}</p>
            </section>
          )}

          {report.expensesCents > 0 && (
            <section className="card">
              <h2>{t('money.byCategory')}</h2>
              <ul className="list">
                {EXPENSE_CATEGORIES.filter((category) => report.byCategory[category] > 0).map((category) => (
                  <li key={category} className="list-item">
                    <span>{t(`expense.${category}`)}</span>
                    <strong>{formatKes(report.byCategory[category])}</strong>
                  </li>
                ))}
              </ul>
            </section>
          )}
        </>
      )}

      {canManage && (
        <>
          <Link to="/money/sales/new" className="btn btn-primary btn-big">
            {t('money.recordSale')}
          </Link>
          <Link to="/money/expenses/new" className="btn btn-big">
            {t('money.recordExpense')}
          </Link>
        </>
      )}

      <div className="row">
        <Link to={`/money/sales?month=${month}`} className="btn-link">
          {t('money.seeSales')}
        </Link>
        <Link to={`/money/expenses?month=${month}`} className="btn-link">
          {t('money.seeExpenses')}
        </Link>
        <Link to={`/money/budgets?month=${month}`} className="btn-link">
          {t('money.seeBudgets')}
        </Link>
      </div>
    </>
  )
}

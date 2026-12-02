import { useLiveQuery } from 'dexie-react-hooks'
import { Link } from 'react-router-dom'
import { MonthPicker, useMonth } from '../components/MonthPicker'
import { useCan, useFarm } from '../farm/FarmContext'
import { useI18n } from '../i18n'
import { formatDay } from '../lib/dates'
import { formatLitres } from '../lib/litres'
import { formatKes } from '../lib/money'
import { monthRange } from '../lib/months'
import { paymentStatus } from '../lib/sales'

export function Sales() {
  const { db } = useFarm()
  const { t, language } = useI18n()
  const canManage = useCan('manage_money')
  const [month, setMonth] = useMonth()

  const sales = useLiveQuery(async () => {
    const { from, to } = monthRange(month)
    const found = await db.milk_sales.where('sold_on').between(from, to, true, true).toArray()
    return found.sort((a, b) => b.sold_on.localeCompare(a.sold_on))
  }, [db, month])
  const buyers = useLiveQuery(() => db.buyers.toArray(), [db])

  // While the buyers are still loading, show nothing rather than a wrong "No buyer".
  const buyerName = (id: string | null) =>
    buyers === undefined ? '' : ((id ? buyers.find((buyer) => buyer.id === id)?.name : undefined) ?? t('sales.unknownBuyer'))
  const total = (sales ?? []).reduce((sum, sale) => sum + sale.amount_cents, 0)

  return (
    <>
      <h1>{t('sales.title')}</h1>
      <MonthPicker month={month} onChange={setMonth} />

      {canManage && (
        <Link to="/money/sales/new" className="btn btn-primary btn-big">
          + {t('sales.new')}
        </Link>
      )}

      {sales && sales.length > 0 ? (
        <>
          <p className="big-number" data-testid="sales-total">{t('sales.monthTotal', { amount: formatKes(total) })}</p>
          <ul className="list card">
            {sales.map((sale) => {
              const status = paymentStatus(sale)
              return (
                <li key={sale.id}>
                  <Link to={`/money/sales/${sale.id}`} className="list-item">
                    <span>
                      <strong>{formatKes(sale.amount_cents)}</strong>
                      <br />
                      <span className="muted">
                        {formatDay(sale.sold_on, language)} · {buyerName(sale.buyer_id)} · {formatLitres(sale.litres)} L
                      </span>
                    </span>
                    <span className={status === 'paid' ? 'tag tag-ok' : 'tag tag-warn'}>{t(`sales.status.${status}`)}</span>
                  </Link>
                </li>
              )
            })}
          </ul>
        </>
      ) : (
        sales && (
          <section className="card">
            <p className="muted">{t('sales.empty')}</p>
          </section>
        )
      )}
    </>
  )
}

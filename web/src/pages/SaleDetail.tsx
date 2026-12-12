import { useLiveQuery } from 'dexie-react-hooks'
import { useState, type FormEvent } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useCan, useFarm } from '../farm/FarmContext'
import type { MilkSale } from '../db/records'
import { recordSalePayment, removeRecord } from '../db/repo'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import { formatDay, todayEAT } from '../lib/dates'
import { formatLitres } from '../lib/litres'
import { formatKes, parseKes } from '../lib/money'
import { parseMpesaCode } from '../lib/mpesa'
import { balanceCents, paymentStatus } from '../lib/sales'
import { newId } from '../lib/uuid'

export function SaleDetail() {
  const { id } = useParams()
  const { db } = useFarm()

  const sale = useLiveQuery(() => db.milk_sales.get(id ?? ''), [db, id])
  // null means "this sale has no buyer"; undefined means "still looking", so nothing flickers.
  const buyerName = useLiveQuery(
    async () => (sale?.buyer_id ? ((await db.buyers.get(sale.buyer_id))?.name ?? null) : null),
    [db, sale?.buyer_id],
  )

  if (!sale) return <SaleMissing />
  return <SaleView sale={sale} buyerName={buyerName} />
}

/** A live query answers "nothing" both while loading and when the sale does not exist, so ask which. */
function SaleMissing() {
  const { t } = useI18n()
  const { db } = useFarm()
  const { id } = useParams()
  const exists = useLiveQuery(async () => (id ? (await db.milk_sales.get(id)) !== undefined : false), [db, id])

  if (exists === undefined) return <p className="muted">{t('common.loading')}</p>
  return (
    <section className="card">
      <p>{t('sales.notFound')}</p>
    </section>
  )
}

function SaleView({ sale, buyerName }: { sale: MilkSale; buyerName: string | null | undefined }) {
  const { db } = useFarm()
  const { t, language } = useI18n()
  const navigate = useNavigate()
  const canManage = useCan('manage_money')

  const [payment, setPayment] = useState('')
  const [mpesaCode, setMpesaCode] = useState('')
  const [error, setError] = useState<MessageKey | null>(null)
  const [overpay, setOverpay] = useState<string | null>(null)

  const status = paymentStatus(sale)
  const balance = balanceCents(sale)

  // Newest first. Empty for sales whose payments have not reached this phone yet.
  const payments =
    useLiveQuery(
      async () => (await db.sale_payments.where('sale_id').equals(sale.id).sortBy('paid_on')).reverse(),
      [db, sale.id],
    ) ?? []

  // Each payment is its own record with its own id; see recordSalePayment.
  async function addPayment(cents: number, receipt: string | null = null) {
    await recordSalePayment(db, sale.id, {
      id: newId(),
      sale_id: sale.id,
      amount_cents: cents,
      paid_on: todayEAT(),
      // A code typed by the farmer is unverified, so it is "reported", never "confirmed".
      source: receipt ? 'mpesa_reported' : 'manual',
      receipt,
    })
  }

  async function recordPayment(event: FormEvent) {
    event.preventDefault()
    setOverpay(null)

    const cents = parseKes(payment)
    if (cents === null || cents <= 0) return setError('sales.invalidPayment')
    if (cents > balance) {
      setError(null)
      return setOverpay(formatKes(balance))
    }

    const code = parseMpesaCode(mpesaCode)
    if (!code.ok) return setError('sales.invalidMpesaCode')
    if (code.code && (await db.sale_payments.filter((p) => p.receipt === code.code).count()) > 0) {
      return setError('sales.mpesaCodeUsed')
    }

    setError(null)
    await addPayment(cents, code.code)
    setPayment('')
    setMpesaCode('')
  }

  async function markPaid() {
    await addPayment(balance)
    setPayment('')
    setError(null)
    setOverpay(null)
  }

  async function remove() {
    if (!window.confirm(t('sales.deleteConfirm'))) return
    await removeRecord(db, 'milk_sales', sale.id)
    navigate('/money/sales')
  }

  return (
    <>
      <h1>{t('sales.detail')}</h1>

      <section className="card">
        <p className="big-number" data-testid="sale-amount">{formatKes(sale.amount_cents)}</p>
        <p className={status === 'paid' ? 'tag tag-ok' : 'tag tag-warn'} data-testid="sale-status">
          {t(`sales.status.${status}`)}
        </p>
        <p className="muted">
          {formatDay(sale.sold_on, language)}
          {buyerName === undefined ? '' : ` · ${buyerName ?? t('sales.unknownBuyer')}`}
        </p>
        <p>{t('sales.litresAt', { litres: formatLitres(sale.litres), price: formatKes(sale.price_cents) })}</p>

        <dl className="stats">
          <div>
            <dt>{t('sales.paid')}</dt>
            <dd data-testid="sale-paid">{formatKes(sale.paid_cents)}</dd>
          </div>
          <div>
            <dt>{t('sales.balance')}</dt>
            <dd data-testid="sale-balance">{formatKes(balance)}</dd>
          </div>
        </dl>
      </section>

      {payments.length > 0 && (
        <section className="card">
          <h2>{t('sales.payments')}</h2>
          <ul aria-label={t('sales.payments')} style={{ listStyle: 'none', padding: 0, margin: 0 }}>
            {payments.map((payment) => (
              <li key={payment.id}>
                <strong>{formatKes(payment.amount_cents)}</strong>
                <span className="muted">
                  {' · '}
                  {formatDay(payment.paid_on, language)}
                  {' · '}
                  {t(`sales.paymentSource.${payment.source}`, { code: payment.receipt ?? '' })}
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}

      {canManage && balance > 0 && (
        <form className="card" onSubmit={recordPayment} noValidate>
          <h2>{t('sales.addPayment')}</h2>
          <div className="field">
            <label htmlFor="payment">{t('sales.paymentAmount')}</label>
            <input id="payment" className="input-big" inputMode="decimal" autoComplete="off" value={payment} onChange={(e) => setPayment(e.target.value)} />
          </div>
          <div className="field">
            <label htmlFor="mpesa-code">
              {t('sales.mpesaCode')} <span className="muted">({t('common.optional')})</span>
            </label>
            <input id="mpesa-code" autoComplete="off" autoCapitalize="characters" value={mpesaCode} onChange={(e) => setMpesaCode(e.target.value)} />
            <p className="muted">{t('sales.mpesaCodeHint')}</p>
          </div>
          {error && <p role="alert" className="error">{t(error)}</p>}
          {overpay && <p role="alert" className="error">{t('sales.overpay', { balance: overpay })}</p>}
          <button type="submit" className="btn btn-primary btn-big">
            {t('sales.recordPayment')}
          </button>
          <button type="button" className="btn btn-big" onClick={() => void markPaid()}>
            {t('sales.markPaid')}
          </button>
        </form>
      )}

      {canManage && (
        <section className="card">
          <p className="muted">{t('sales.correctHint')}</p>
          <button type="button" className="btn btn-danger" onClick={() => void remove()}>
            {t('common.delete')}
          </button>
        </section>
      )}
    </>
  )
}

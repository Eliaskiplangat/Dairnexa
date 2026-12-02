import { useLiveQuery } from 'dexie-react-hooks'
import { useState, type FormEvent } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useCan, useFarm } from '../farm/FarmContext'
import type { MilkSale } from '../db/records'
import { removeRecord, saveRecord } from '../db/repo'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import { formatDay } from '../lib/dates'
import { formatLitres } from '../lib/litres'
import { formatKes, parseKes } from '../lib/money'
import { balanceCents, paymentStatus } from '../lib/sales'
import { useOptionalAuth } from '../auth/AuthContext'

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
  const { db, farm } = useFarm()
  const { t, language } = useI18n()
  const navigate = useNavigate()
  const canManage = useCan('manage_money')

  const [payment, setPayment] = useState('')
  const [error, setError] = useState<MessageKey | null>(null)
  const [overpay, setOverpay] = useState<string | null>(null)

  const auth = useOptionalAuth()
  const payments = auth?.services.payments

  const [mpesaPhone, setMpesaPhone] = useState('')
  const [mpesaStatus, setMpesaStatus] = useState<string | null>(null)
  const [mpesaBusy, setMpesaBusy] = useState(false)

  const status = paymentStatus(sale)
  const balance = balanceCents(sale)

  async function recordPayment(event: FormEvent) {
    event.preventDefault()
    setOverpay(null)

    const cents = parseKes(payment)
    if (cents === null || cents <= 0) return setError('sales.invalidPayment')
    if (cents > balance) {
      setError(null)
      return setOverpay(formatKes(balance))
    }

    setError(null)
    // The new total paid, not the increment: sending a total means a retry can never count twice.
    await saveRecord(db, 'milk_sales', { ...sale, paid_cents: sale.paid_cents + cents }, 'update')
    setPayment('')
  }

  async function markPaid() {
    await saveRecord(db, 'milk_sales', { ...sale, paid_cents: sale.amount_cents }, 'update')
    setPayment('')
    setError(null)
    setOverpay(null)
  }

  async function remove() {
    if (!window.confirm(t('sales.deleteConfirm'))) return
    await removeRecord(db, 'milk_sales', sale.id)
    navigate('/money/sales')
  }

  async function startMpesa(event: FormEvent) {
    event.preventDefault()
    if (!payments) return setMpesaStatus(t('mpesa.unavailable'))

    const cents = parseKes(payment)
    if (cents === null || cents <= 0) return setMpesaStatus(t('mpesa.invalidAmount'))
    if (cents > balance) return setMpesaStatus(t('mpesa.overpay'))

    const phone = mpesaPhone.trim()
    if (!phone) return setMpesaStatus(t('mpesa.phoneRequired'))

    setMpesaBusy(true)
    setMpesaStatus(t('mpesa.starting'))

    const farmId = farm.id
    const result = await payments.initiateMpesa(farmId, sale.id, phone, cents)
    if (!result.ok) {
      setMpesaBusy(false)
      setMpesaStatus(result.reason === 'offline' ? t('error.offline') : t('mpesa.failed'))
      return
    }

    const transaction = result.data?.transaction
    if (!transaction?.checkout_request_id) {
      setMpesaBusy(false)
      setMpesaStatus(t('mpesa.failed'))
      return
    }

    setMpesaStatus(t('mpesa.pending'))

    for (let attempt = 0; attempt < 30; attempt++) {
      await new Promise((resolve) => setTimeout(resolve, 3000))
      const status = await payments.mpesaStatus(farmId, sale.id, transaction.checkout_request_id)
      if (!status.ok) continue

      const current = status.data?.transaction
      if (!current) continue
      if (current.status === 'success') {
        await saveRecord(db, 'milk_sales', { ...sale, paid_cents: sale.paid_cents + cents }, 'update')
        setMpesaBusy(false)
        setMpesaStatus(t('mpesa.success'))
        setPayment('')
        return
      }
      if (current.status === 'failed') {
        setMpesaBusy(false)
        setMpesaStatus(t('mpesa.failed'))
        return
      }
    }

    setMpesaBusy(false)
    setMpesaStatus(t('mpesa.timeout'))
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

      {canManage && balance > 0 && (
        <form className="card" onSubmit={recordPayment} noValidate>
          <h2>{t('sales.addPayment')}</h2>
          <div className="field">
            <label htmlFor="payment">{t('sales.paymentAmount')}</label>
            <input id="payment" className="input-big" inputMode="decimal" autoComplete="off" value={payment} onChange={(e) => setPayment(e.target.value)} />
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

      {payments && (
        <form className="card" onSubmit={startMpesa} noValidate>
          <h2>{t('mpesa.title')}</h2>
          <div className="field">
            <label htmlFor="mpesa-phone">{t('mpesa.phone')}</label>
            <input id="mpesa-phone" inputMode="tel" autoComplete="tel" value={mpesaPhone} onChange={(event) => setMpesaPhone(event.target.value)} placeholder="0712 345 678" />
          </div>
          {mpesaStatus && <p role="status" className="muted">{mpesaStatus}</p>}
          <button type="submit" className="btn btn-primary btn-big" disabled={mpesaBusy}>
            {t('mpesa.payWithMpesa')}
          </button>
        </form>
      )}
    </>
  )
}

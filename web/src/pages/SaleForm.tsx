import { useLiveQuery } from 'dexie-react-hooks'
import { useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router-dom'
import { useFarm } from '../farm/FarmContext'
import type { Buyer, MilkSale } from '../db/records'
import { saveRecord } from '../db/repo'
import { useI18n } from '../i18n'
import type { MessageKey } from '../i18n/messages'
import { todayEAT } from '../lib/dates'
import { parseSaleLitres } from '../lib/litres'
import { formatKes, parseKes } from '../lib/money'
import { loadLastPrice, saveLastPrice } from '../lib/prefs'
import { saleAmountCents } from '../lib/sales'
import { newId } from '../lib/uuid'

const BUYER_KINDS: Buyer['kind'][] = ['cooperative', 'broker', 'household', 'other']

/** No dairy price per litre is anywhere near KES 10,000; anything above is a typing slip. */
const MAX_PRICE_CENTS = 1_000_000

export function SaleForm() {
  const { db, farm } = useFarm()
  const { t } = useI18n()
  const navigate = useNavigate()
  const today = todayEAT()

  const buyers = useLiveQuery(() => db.buyers.orderBy('name').toArray(), [db]) ?? []

  const [date, setDate] = useState(today)
  const [litres, setLitres] = useState('')
  const [price, setPrice] = useState(() => loadLastPrice(farm.id))
  const [buyerId, setBuyerId] = useState('')
  const [addingBuyer, setAddingBuyer] = useState(false)
  const [buyerName, setBuyerName] = useState('')
  const [buyerKind, setBuyerKind] = useState<Buyer['kind']>('cooperative')
  const [received, setReceived] = useState('')
  const [error, setError] = useState<MessageKey | null>(null)

  const parsedLitres = parseSaleLitres(litres)
  const priceCents = parseKes(price)
  const validPrice = priceCents !== null && priceCents > 0 && priceCents <= MAX_PRICE_CENTS
  const total = parsedLitres && validPrice ? saleAmountCents(parsedLitres, priceCents) : null

  async function save(event: FormEvent) {
    event.preventDefault()

    if (!parsedLitres) return setError('sales.invalidLitres')
    if (!validPrice || total === null) return setError('sales.invalidPrice')

    let receivedCents = 0
    if (received.trim()) {
      const parsed = parseKes(received)
      if (parsed === null) return setError('sales.invalidReceived')
      receivedCents = parsed
    }
    if (receivedCents > total) return setError('sales.receivedTooMuch')

    let chosenBuyer: string | null = buyerId || null
    if (addingBuyer) {
      if (!buyerName.trim()) return setError('sales.buyerNameRequired')
      const buyer: Buyer = { id: newId(), name: buyerName.trim(), kind: buyerKind, phone: null }
      // Saved first, so the buyer reaches the server before the sale that refers to them.
      await saveRecord(db, 'buyers', buyer, 'create')
      chosenBuyer = buyer.id
    }

    const sale: MilkSale = {
      id: newId(),
      buyer_id: chosenBuyer,
      sold_on: date,
      litres: parsedLitres,
      price_cents: priceCents,
      amount_cents: total,
      paid_cents: receivedCents,
      notes: null,
    }
    await saveRecord(db, 'milk_sales', sale, 'create')

    saveLastPrice(farm.id, price.trim())
    navigate('/money/sales')
  }

  return (
    <>
      <h1>{t('sales.new')}</h1>

      <form className="card" onSubmit={save} noValidate>
        <div className="field">
          <label htmlFor="sold-on">{t('sales.date')}</label>
          <input id="sold-on" type="date" value={date} max={today} onChange={(e) => e.target.value && setDate(e.target.value)} />
        </div>

        <div className="field">
          <label htmlFor="sale-litres">{t('sales.litres')}</label>
          <input id="sale-litres" className="input-big" inputMode="decimal" autoComplete="off" value={litres} onChange={(e) => setLitres(e.target.value)} />
        </div>

        <div className="field">
          <label htmlFor="sale-price">{t('sales.price')}</label>
          <input id="sale-price" className="input-big" inputMode="decimal" autoComplete="off" value={price} onChange={(e) => setPrice(e.target.value)} />
        </div>

        {total !== null && (
          <p className="big-number" data-testid="sale-total" role="status">
            {t('sales.totalPreview', { amount: formatKes(total) })}
          </p>
        )}

        {!addingBuyer ? (
          <div className="field">
            <label htmlFor="buyer">{t('sales.buyer')}</label>
            <select id="buyer" value={buyerId} onChange={(e) => setBuyerId(e.target.value)}>
              <option value="">{t('sales.noBuyer')}</option>
              {buyers.map((buyer) => (
                <option key={buyer.id} value={buyer.id}>
                  {buyer.name}
                </option>
              ))}
            </select>
            <button type="button" className="btn-link" onClick={() => setAddingBuyer(true)}>
              {t('sales.newBuyer')}
            </button>
          </div>
        ) : (
          <>
            <div className="field">
              <label htmlFor="buyer-name">{t('sales.buyerName')}</label>
              <input id="buyer-name" value={buyerName} onChange={(e) => setBuyerName(e.target.value)} autoComplete="off" />
            </div>
            <fieldset className="chips">
              <legend>{t('sales.buyerKind')}</legend>
              {BUYER_KINDS.map((kind) => (
                <label key={kind} className="chip">
                  <input type="radio" name="buyer-kind" checked={buyerKind === kind} onChange={() => setBuyerKind(kind)} />
                  <span>{t(`sales.kind.${kind}`)}</span>
                </label>
              ))}
            </fieldset>
            <button type="button" className="btn-link" onClick={() => setAddingBuyer(false)}>
              {t('common.cancel')}
            </button>
          </>
        )}

        <div className="field">
          <label htmlFor="received">
            {t('sales.received')} <span className="muted">({t('common.optional')})</span>
          </label>
          <input id="received" inputMode="decimal" autoComplete="off" value={received} onChange={(e) => setReceived(e.target.value)} />
        </div>

        {error && <p role="alert" className="error">{t(error)}</p>}

        <button type="submit" className="btn btn-primary btn-big">
          {t('common.save')}
        </button>
        <button type="button" className="btn btn-big" onClick={() => navigate('/money/sales')}>
          {t('common.cancel')}
        </button>
      </form>
    </>
  )
}

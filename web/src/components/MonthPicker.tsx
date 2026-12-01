import { useSearchParams } from 'react-router-dom'
import { useI18n } from '../i18n'
import { currentMonth, formatMonth, isMonth, shiftMonth } from '../lib/months'

/** The month being looked at lives in the address (?month=2026-11), so Back works and it can be shared. */
export function useMonth(): [string, (month: string) => void] {
  const [params, setParams] = useSearchParams()
  const raw = params.get('month')
  const month = isMonth(raw) ? raw : currentMonth()

  return [month, (next) => setParams(next === currentMonth() ? {} : { month: next }, { replace: true })]
}

export function MonthPicker({ month, onChange }: { month: string; onChange: (month: string) => void }) {
  const { t, language } = useI18n()

  return (
    <div className="month-picker">
      <button type="button" className="btn btn-small" aria-label={t('money.prevMonth')} onClick={() => onChange(shiftMonth(month, -1))}>
        ◀
      </button>
      <strong>{formatMonth(month, language)}</strong>
      <button
        type="button"
        className="btn btn-small"
        aria-label={t('money.nextMonth')}
        disabled={month >= currentMonth()}
        onClick={() => onChange(shiftMonth(month, 1))}
      >
        ▶
      </button>
    </div>
  )
}

import type { FarmDB } from '../db/db'
import type { Expense, ExpenseCategory, MilkRecord, MilkSale } from '../db/records'
import { fromHundredths, sumLitres, toHundredths } from './litres'
import { monthRange } from './months'

export const EXPENSE_CATEGORIES: ExpenseCategory[] = ['feed', 'vet', 'labour', 'transport', 'other']

export interface MonthlyReport {
  month: string
  litresProduced: string
  litresSold: string
  incomeCents: number
  expensesCents: number
  profitCents: number
  byCategory: Record<ExpenseCategory, number>
  feedCostCents: number
  /** Cents of feed spending per litre produced; null when no milk was recorded. */
  feedCostPerLitreCents: number | null
  /** Money buyers still owe, across all time. */
  outstandingCents: number
}

const sum = (values: number[]) => values.reduce((total, value) => total + value, 0)

/**
 * The monthly summary, worked out on the phone from the farm's own records, so it works
 * offline and matches the server's /reports/monthly. Pure: give it the month's records.
 */
export function buildReport(
  month: string,
  milk: Pick<MilkRecord, 'litres'>[],
  sales: Pick<MilkSale, 'litres' | 'amount_cents'>[],
  expenses: Pick<Expense, 'category' | 'amount_cents'>[],
  allSales: Pick<MilkSale, 'amount_cents' | 'paid_cents'>[],
): MonthlyReport {
  const litresProduced = sumLitres(milk.map((record) => record.litres))
  const incomeCents = sum(sales.map((sale) => sale.amount_cents))
  const expensesCents = sum(expenses.map((expense) => expense.amount_cents))

  const byCategory = Object.fromEntries(EXPENSE_CATEGORIES.map((category) => [category, 0])) as Record<ExpenseCategory, number>
  for (const expense of expenses) byCategory[expense.category] += expense.amount_cents

  const producedHundredths = toHundredths(litresProduced)
  const feedCostCents = byCategory.feed

  return {
    month,
    litresProduced,
    litresSold: sumLitres(sales.map((sale) => sale.litres)),
    incomeCents,
    expensesCents,
    profitCents: incomeCents - expensesCents,
    byCategory,
    feedCostCents,
    // cents per litre = feed cents / (hundredths / 100), rounded half up to a whole cent
    feedCostPerLitreCents:
      producedHundredths > 0
        ? Math.floor((2 * feedCostCents * 100 + producedHundredths) / (2 * producedHundredths))
        : null,
    outstandingCents: sum(allSales.map((sale) => Math.max(0, sale.amount_cents - sale.paid_cents))),
  }
}

export async function loadReport(db: FarmDB, month: string): Promise<MonthlyReport> {
  const { from, to } = monthRange(month)
  const [milk, sales, expenses, allSales] = await Promise.all([
    db.milk_records.where('recorded_on').between(from, to, true, true).toArray(),
    db.milk_sales.where('sold_on').between(from, to, true, true).toArray(),
    db.expenses.where('spent_on').between(from, to, true, true).toArray(),
    db.milk_sales.toArray(),
  ])
  return buildReport(month, milk, sales, expenses, allSales)
}

export { fromHundredths }

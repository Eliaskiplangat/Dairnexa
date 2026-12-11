import Dexie, { type Table } from 'dexie'
import type {
  Animal,
  Buyer,
  Calving,
  Expense,
  HeatEvent,
  Insemination,
  MetaRow,
  MilkRecord,
  MilkSale,
  OutboxItem,
  PregnancyCheck,
  Reminder,
  SalePayment,
} from './records'

/**
 * One local database per farm, holding a copy of that farm's data plus the outbox of
 * changes not yet sent. The phone reads and writes only this; syncing is separate.
 */
export class FarmDB extends Dexie {
  animals!: Table<Animal, string>
  milk_records!: Table<MilkRecord, string>
  buyers!: Table<Buyer, string>
  milk_sales!: Table<MilkSale, string>
  sale_payments!: Table<SalePayment, string>
  expenses!: Table<Expense, string>
  heat_events!: Table<HeatEvent, string>
  inseminations!: Table<Insemination, string>
  pregnancy_checks!: Table<PregnancyCheck, string>
  calvings!: Table<Calving, string>
  reminders!: Table<Reminder, string>
  outbox!: Table<OutboxItem, number>
  meta!: Table<MetaRow, string>

  constructor(farmId: string) {
    super(`dairnexa-farm-${farmId}`)

    this.version(1).stores({
      animals: 'id, tag, status',
      milk_records: 'id, recorded_on, animal_id',
      buyers: 'id, name',
      milk_sales: 'id, sold_on',
      expenses: 'id, spent_on, category',
      heat_events: 'id, animal_id, observed_on',
      inseminations: 'id, animal_id, inseminated_on',
      pregnancy_checks: 'id, animal_id, insemination_id',
      calvings: 'id, animal_id, calved_on',
      reminders: 'id, due_on, status, animal_id',
      outbox: '++seq, [table+id]',
      meta: 'key',
    })

    // Version 2 adds the payments ledger. Phones that synced before it existed skipped
    // those rows but still moved their cursor past them, so the cursor starts over: the
    // next sync re-reads everything, which is safe because applying a change twice is harmless.
    this.version(2)
      .stores({ sale_payments: 'id, sale_id, paid_on' })
      .upgrade((tx) => tx.table('meta').put({ key: 'cursor', value: 0 }))
  }
}

const open = new Map<string, FarmDB>()

export function getFarmDb(farmId: string): FarmDB {
  let db = open.get(farmId)
  if (!db) {
    db = new FarmDB(farmId)
    open.set(farmId, db)
  }
  return db
}

/** Test helper: close and forget every open database. */
export async function closeAllDbs(): Promise<void> {
  for (const db of open.values()) db.close()
  open.clear()
}

export async function getCursor(db: FarmDB): Promise<number> {
  const row = await db.meta.get('cursor')
  return typeof row?.value === 'number' ? row.value : 0
}

export async function getLastSyncedAt(db: FarmDB): Promise<number | null> {
  const row = await db.meta.get('lastSyncedAt')
  return typeof row?.value === 'number' ? row.value : null
}

import type { components } from './schema'
import { call, type ApiClient } from './client'

export type BudgetReport = components['schemas']['BudgetReport']

export function createBudgetApi(client: ApiClient) {
  return {
    get: (farmId: string, month: string) =>
      call(() =>
        client.GET('/farms/{farm_id}/budgets', {
          params: { path: { farm_id: farmId }, query: { month } },
        }),
      ),

    set: (farmId: string, month: string, category: string, planned_cents: number) =>
      call(() =>
        client.PUT('/farms/{farm_id}/budgets', {
          params: { path: { farm_id: farmId } },
          body: { month, category, planned_cents } as components['schemas']['BudgetUpsert'],
        }),
      ),
  }
}

export type BudgetApi = ReturnType<typeof createBudgetApi>

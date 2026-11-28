import type { components } from './schema'
import { call, type ApiClient } from './client'
import type { Mutation, SyncApi } from '../sync/types'

type SchemaMutation = components['schemas']['SyncMutation']

export function createSyncApi(client: ApiClient): SyncApi {
  return {
    push: (farmId, mutations: Mutation[]) =>
      call(() =>
        client.POST('/farms/{farm_id}/sync/push', {
          params: { path: { farm_id: farmId } },
          body: { mutations: mutations as SchemaMutation[] },
        }),
      ),

    pull: (farmId, cursor, limit) =>
      call(() =>
        client.GET('/farms/{farm_id}/sync/pull', {
          params: { path: { farm_id: farmId }, query: { cursor, limit } },
        }),
      ) as ReturnType<SyncApi['pull']>,
  }
}

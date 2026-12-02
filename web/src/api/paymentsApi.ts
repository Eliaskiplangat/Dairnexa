import { call, type ApiClient } from './client'

export function createPaymentsApi(client: ApiClient) {
  return {
    initiateMpesa: (farmId: string, saleId: string, phone: string, amountCents: number) =>
      call(() =>
        client.POST('/farms/{farm_id}/sales/{id}/mpesa', {
          params: { path: { farm_id: farmId, id: saleId } },
          body: { phone, amount_cents: amountCents },
        }),
      ),

    mpesaStatus: (farmId: string, saleId: string, checkoutRequestId: string) =>
      call(() =>
        client.GET('/farms/{farm_id}/sales/{id}/mpesa/{checkout_request_id}', {
          params: {
            path: {
              farm_id: farmId,
              id: saleId,
              checkout_request_id: checkoutRequestId,
            },
          },
        }),
      ),
  }
}

export type PaymentsApi = ReturnType<typeof createPaymentsApi>

# M-Pesa setup

Dairnexa supports Safaricom Daraja STK Push for milk-sale payments.

## Environment variables

Set these on the API server:

| Variable | Meaning |
|---|---|
| `MPESA_CONSUMER_KEY` | Daraja application consumer key |
| `MPESA_CONSUMER_SECRET` | Daraja application consumer secret |
| `MPESA_SHORTCODE` | M-Pesa Paybill or Till number |
| `MPESA_PASSKEY` | Daraja Lipa Na M-Pesa passkey |
| `MPESA_CALLBACK_URL` | Public HTTPS callback, for example `https://api.example.com/api/payments/mpesa/callback` |
| `MPESA_ENV` | `production` for live Daraja, any other value for sandbox |

For the local API, use the Daraja sandbox. The callback URL must be reachable from Safaricom, not `localhost`.

## Flow

1. The owner enters a phone number and amount on the sale screen.
2. `POST /api/farms/:farm_id/sales/:id/mpesa` starts STK Push.
3. Safaricom calls `POST /api/payments/mpesa/callback`.
4. A matching successful callback updates the M-Pesa transaction and the sale balance.
5. Callbacks are idempotent by checkout request ID and M-Pesa receipt.

## Safety

- Amounts are stored as whole cents.
- Only a whole-shilling amount is accepted: cents must be a multiple of 100.
- Payments cannot exceed the sale balance.
- A callback amount must match the requested amount.
- Callback retries do not count a payment twice.
- A successful callback also queues a local sale update only after reconciliation; manual payment entry remains available.

## Testing

In tests, `Dairnexa.Payments.TestAdapter` returns a pending transaction immediately. Callback behavior is exercised with real database records and simulated Daraja callback payloads.

Before production:

- Register the callback URL in Daraja.
- Test on the Safaricom sandbox.
- Verify HTTPS and callback logging.
- Use production consumer credentials and an approved short code.
- Confirm each successful receipt appears once in `mpesa_transactions` and once in the sale balance.

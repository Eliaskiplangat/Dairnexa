# SMS setup

Dairnexa sends two kinds of SMS: login codes, and a daily reminder digest
(8:00 Kenya time) to each farm's owners.

## Development

Nothing to set up. SMS are printed to the server console, including login codes.

Try the reminder digest:

1. Record an insemination dated 21 days ago (`POST /api/farms/:id/inseminations`).
   Its "check for heat" reminder is then due today.
2. Run `mix dairnexa.dispatch_reminders` and read the text in the console.

## Africa's Talking

1. Create an account at https://africastalking.com and open the **Sandbox** app.
2. Create an API key.
3. Start the server with:

       AT_USERNAME=sandbox AT_API_KEY=your-key mix phx.server

   Sandbox messages show up in the simulator on the Africa's Talking dashboard.

## Going live

| Variable | Meaning |
|---|---|
| `AT_API_KEY` | Turns real SMS on. Without it, messages are logged (dev) or dropped (prod). |
| `AT_USERNAME` | Your Africa's Talking username (`sandbox` for the sandbox). |
| `AT_ENV` | `production` to use the live API. Anything else uses the sandbox. |
| `AT_SENDER_ID` | Optional approved sender name. Registering one takes time, so apply early. |

Before launch:

- Reminder SMS is English-only; review the wording in `lib/dairnexa/notifications/reminder_digest.ex` before launch.
- Top up the Africa's Talking balance and set a low-balance alert.
- Check the delivery log: `select status, count(*) from sms_deliveries group by 1;`

## Behaviour worth knowing

- One digest per owner per set of reminders; retries never double-send (`sms_deliveries.dedupe_key`).
- Reminders overdue by more than 7 days are not texted (they stay visible in the app).
- Failed sends are retried automatically (5 attempts) and logged with `status = failed`.
- Login codes are never stored in the delivery log.

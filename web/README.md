# Dairnexa: web app (PWA)

The farmer's app. Installable on a phone, **works with no internet**, and syncs with the API
in `../api` whenever there is a connection.

Built so far: sign-in by SMS code, farm setup, **recording milk** (whole herd or per cow), the
**cow list**, **money** (milk sales with part payments, buyers, expenses including feed
purchases, and a monthly profit summary), a home screen with today's total and due reminders,
settings and sync status. The app is English-only. Budgets and breeding screens are included.

## Run it

You need Node 22 (`node --version`; on Fedora: `sudo dnf install nodejs npm`).

    cd web
    npm install
    npm run dev          # http://localhost:5173

The API must be running too (`cd api && mix phx.server`). The dev server forwards `/api` to
`localhost:4000`, so there is no CORS to set up. Sign in with any phone number: in development
the SMS code is printed in the Phoenix terminal.

| Command | What it does |
|---|---|
| `npm run dev` | Dev server with live reload |
| `npm test` | All tests (about 335) |
| `npm run test:slow` | All tests again, with the database made slow (see below) |
| `npm run typecheck` | TypeScript check |
| `npm run build` | Production build into `dist/`, including the service worker |
| `npm run preview` | Serve the production build locally |
| `npm run gen:api` | Regenerate `src/api/schema.d.ts` from `../docs/openapi.json` |

## How it works

**The phone's own database is the source of truth.** Screens read and write only IndexedDB
(through Dexie). Syncing is a separate background job. That is why saving is instant and
works anywhere.

    screen ──save──▶ local table + outbox   (one transaction)
                          │
              sync engine │  push the outbox, then pull what changed
                          ▼
                       the API   (docs/sync-protocol.md)

- **Outbox** (`src/db/repo.ts`): every change is queued next to being saved. Several edits of
  one record become one queued change that keeps its place in line, so a cow always reaches
  the server before the milk records that refer to her.
- **Sync engine** (`src/sync/engine.ts`): sends the outbox in order, then pulls changes from a
  saved cursor. Safe to repeat, because every record has a phone-generated id. It never loses
  an edit made during a sync, and never overwrites an unsent edit with a server copy.
- **Scheduler** (`src/sync/controller.ts`): decides *when*: shortly after a save, when the
  connection returns, when the app comes to the front, and every minute while open.
- **Refused changes** stay on the phone, flagged, and appear in Settings so the person can
  fix or remove them. Nothing is dropped silently.
- **One database per farm** (`dairnexa-farm-<id>`), so farms never mix, and signing out keeps
  unsent work on the phone.

## Where things are

    src/
      api/        typed API client (schema.d.ts is generated from the OpenAPI spec)
      auth/       session storage and sign-in state
      db/         records, the Dexie schema, and the outbox repository
      sync/       engine (what), controller (when), shared types
      i18n/       English and Kiswahili strings (the compiler checks both are complete)
      lib/        money, litres, dates (Kenya time), permissions: small and well tested
      pages/      one file per screen
      components/ layout, sync badge, permission gate
      test/       test helpers and an in-memory fake of the server

## Adding another synced record type (e.g. sales)

1. Add its shape to `src/db/records.ts` and to `TableRecords` / `WRITABLE_TABLES`.
2. Add its table and indexes to the Dexie schema in `src/db/db.ts` **as a new `version(2)`**
   (never edit version 1: phones in the field already have it).
3. Save with `saveRecord(db, 'milk_sales', record, 'create')`. Syncing needs no other change.
4. Add the screen under `src/pages/`, a route in `src/App.tsx`, strings in `src/i18n/messages.ts`.
5. If the server's permissions or tables changed: `mix dairnexa.openapi` in `api/`, then
   `npm run gen:api` here. `npm test` fails if the app's permission table disagrees with the server.

## Writing tests that do not flake

Screens read the database through live queries, so the screen catches up a moment *after* the
database changes. A test that checks the screen the instant the database changes passes on a fast
machine and fails on a slow one. Rules that avoid it:

- Assert on the screen with `await waitFor(() => expect(...))`, or `findBy...` for something that
  will *appear*. Never check the screen straight after awaiting a database read.
- `expect(await screen.findByTestId('x')).toHaveTextContent('y')` is a trap: `findBy` returns as
  soon as the element exists, even if it still shows old text, and the assertion never retries.
  Use `await waitFor(() => expect(screen.getByTestId('x')).toHaveTextContent('y'))`.
- To check something has *gone*, first make sure it was there, then `waitFor` its absence.
- Before choosing from a list that loads (a dropdown of cows), wait for an option to exist.

`npm run test:slow` makes the in-memory database answer after a random delay (up to 12 ms, or set
`SLOW_DB=30` for more), like a cheap phone. Run it before committing tests: a test that only passes
when the database is instant has a race in it, and this finds it.

## Money rules

Money screens are for the **owner** only (the server enforces it; the app just hides them).

- **Sales and expenses cannot be edited after saving.** The server only accepts a payment
  change on an existing sale and nothing at all on an existing expense, so an edit would show a
  value on the phone that the server never has. To fix a mistake, delete it and enter it again;
  the screens say so. Milk records and cows *can* be edited.
- **A payment is sent as the new total paid, not as an increment**, so a retry can never count
  it twice. A sale and a payment recorded before the first sync travel as one change, which is
  why the server accepts `paid_cents` on a new sale (see `api/test/dairnexa/sync_paid_test.exs`).
- **A new buyer is saved before the sale that names them**, so the server meets the buyer first.
- **The monthly summary is worked out on the phone** from its own records (`src/lib/report.ts`),
  so it works offline. A test builds the same month as the server's own report test and checks
  the answers match.
- **A sale's amount** is litres x price in whole cents, rounded half up, exactly as the server
  does it (`src/lib/sales.ts`), with the server's own examples as test cases.

## Money and numbers

- Money is whole **cents** (KES x 100), never a float: see `src/lib/money.ts`.
- Litres are decimal **strings** (`"12.5"`) and are added in hundredths: see `src/lib/litres.ts`.
- "Today" is Kenya time (UTC+3): see `src/lib/dates.ts`.

## Deploying

Service workers only run over **HTTPS** (and on `localhost`). Either serve this app and the API
from one domain, or build with `VITE_API_URL=https://api.example.com/api npm run build` and set
`CORS_ORIGINS=https://app.example.com` on the API (see `docs/api.md`).

## Before real farmers use it

- Have a Kiswahili speaker (ideally a farmer) review `src/i18n/messages.ts`.
- Try it on a cheap Android phone on a slow connection, in a bright place.
- Install it (browser menu, "Add to Home screen") and test with airplane mode on.

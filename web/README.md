# Cheboin Dairy: web app (PWA)

The farmer's app. Installable on a phone, **works with no internet**, and syncs with the API
in `../api` whenever there is a connection.

Built so far: sign-in by SMS code, farm setup, **recording milk** (whole herd or per cow),
the **cow list**, a home screen with today's total and due reminders, settings and sync status.
English and Kiswahili. Money, reports and breeding screens come next.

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
| `npm test` | All tests (about 230) |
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
- **One database per farm** (`cheboin-farm-<id>`), so farms never mix, and signing out keeps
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
5. If the server's permissions or tables changed: `mix cheboin.openapi` in `api/`, then
   `npm run gen:api` here. `npm test` fails if the app's permission table disagrees with the server.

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

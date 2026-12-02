# Using the API from the PWA

## The contract

`docs/openapi.json` describes every endpoint, request body and response. It is generated
from `api/lib/dairnexa_web/api_spec.ex`. Two tests keep it honest:

- adding a route without describing it in the spec fails the build
- changing the spec without regenerating `docs/openapi.json` fails the build

After changing the API, run this from `api/` and commit the result:

    mix dairnexa.openapi

While the server runs, the same document is at `GET /api/openapi.json` and an interactive
version (Swagger UI, needs internet) is at http://localhost:4000/api/docs.

## TypeScript types for the PWA

    npx openapi-typescript ../docs/openapi.json -o src/api/schema.d.ts

Re-run it whenever `docs/openapi.json` changes, so the compiler tells you what broke.

## Conventions

- Money is an integer number of cents (KES x 100). Never a float.
- Decimals (litres) are strings: `"12.5"`.
- Dates are `YYYY-MM-DD`; "today" is Kenya time (UTC+3).
- Records created on a phone get a client-generated UUID `id`, so retries are safe.
- Errors: `401` no/invalid token, `403` your role cannot do this, `404` not found or not your
  farm, `422` invalid data (`{"errors": {"field": ["message"]}}`).
- Offline sync has its own document: `docs/sync-protocol.md`.

## CORS

The browser app may only call the API from origins listed in the allow-list.

| Environment | Where it is set |
|---|---|
| Development | `config/dev.exs`: `http://localhost:5173` (Vite) and `http://localhost:3000` |
| Tests | `config/test.exs` |
| Production | `CORS_ORIGINS` environment variable, comma separated, e.g. `https://app.dairnexa.example` |

Any other origin gets no CORS headers, so the browser refuses the response. Authentication
is a bearer token (not a cookie), so there is no cross-site cookie risk.

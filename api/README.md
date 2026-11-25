# Cheboin Dairy

A digital record-keeping system for smallholder dairy farmers in Cheboin, Kenya:
milk records, milk sales, feed and expenses, budgets, and reproduction tracking.
Offline-first, with SMS/USSD support planned for feature phones.

## Status
Early development. Backend scaffold only.

## Structure
- `api/`  Phoenix (Elixir) JSON API + PostgreSQL
- `web/`  React PWA (planned)
- `docs/` Architecture and design notes (planned)

## Getting started (backend)
Requirements: Elixir/Erlang, PostgreSQL 15+

    cd api
    mix deps.get
    mix ecto.create
    mix test
    mix phx.server

## Contributing
- Branch from `main`: `feat/...`, `fix/...`
- Open a pull request; run `mix format` and `mix test` first
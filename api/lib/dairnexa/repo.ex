defmodule Dairnexa.Repo do
  use Ecto.Repo,
    otp_app: :dairnexa,
    adapter: Ecto.Adapters.Postgres
end

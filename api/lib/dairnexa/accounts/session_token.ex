defmodule Dairnexa.Accounts.SessionToken do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "session_tokens" do
    field :token_hash, :binary
    field :device, :string
    field :expires_at, :utc_datetime_usec

    belongs_to :user, Dairnexa.Accounts.User

    timestamps(updated_at: false, type: :utc_datetime_usec)
  end
end

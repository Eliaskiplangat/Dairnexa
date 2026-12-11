defmodule Dairnexa.Accounts.OtpCode do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "otp_codes" do
    field :phone, :string
    field :code_hash, :string
    field :attempts, :integer, default: 0
    field :expires_at, :utc_datetime_usec
    field :consumed_at, :utc_datetime_usec
    field :requested_ip, :string

    timestamps(updated_at: false, type: :utc_datetime_usec)
  end
end

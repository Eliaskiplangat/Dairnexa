defmodule Dairnexa.Notifications.SmsDelivery do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "sms_deliveries" do
    field :phone, :string
    field :kind, :string
    field :dedupe_key, :string
    field :body, :string
    field :status, Ecto.Enum, values: [:sent, :failed]
    field :error, :string
    field :sent_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :user, Dairnexa.Accounts.User

    timestamps(type: :utc_datetime_usec)
  end
end

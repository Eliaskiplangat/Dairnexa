defmodule Dairnexa.Reproduction.Reminder do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @kinds [:return_to_heat, :pregnancy_check, :dry_off, :expected_calving, :ready_to_rebreed]

  schema "reminders" do
    field :sync_cursor, :integer
    field :source_id, :binary_id
    field :kind, Ecto.Enum, values: @kinds
    field :due_on, :date
    field :status, Ecto.Enum, values: [:pending, :done, :cancelled], default: :pending
    field :notified_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :animal, Dairnexa.Herd.Animal

    timestamps(type: :utc_datetime_usec)
  end

  def kinds, do: @kinds
end

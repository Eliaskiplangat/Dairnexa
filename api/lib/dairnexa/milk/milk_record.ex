defmodule Dairnexa.Milk.MilkRecord do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id

  schema "milk_records" do
    field :sync_cursor, :integer
    field :recorded_on, :date
    field :session, Ecto.Enum, values: [:morning, :midday, :evening]
    field :litres, :decimal
    field :notes, :string
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :animal, Dairnexa.Herd.Animal

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(record, attrs) do
    record
    |> cast(attrs, [:id, :animal_id, :recorded_on, :session, :litres, :notes])
    |> validate_required([:id, :farm_id, :recorded_on, :session, :litres])
    |> validate_number(:litres, greater_than_or_equal_to: 0, less_than: 100)
  end
end

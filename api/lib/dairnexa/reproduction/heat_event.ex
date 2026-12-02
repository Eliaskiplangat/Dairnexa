defmodule Dairnexa.Reproduction.HeatEvent do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id

  schema "heat_events" do
    field :sync_cursor, :integer
    field :observed_on, :date
    field :notes, :string
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :animal, Dairnexa.Herd.Animal

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(event, attrs) do
    event
    |> cast(attrs, [:id, :animal_id, :observed_on, :notes])
    |> validate_required([:id, :farm_id, :animal_id, :observed_on])
  end
end

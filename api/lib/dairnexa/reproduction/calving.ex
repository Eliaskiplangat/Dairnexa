defmodule Dairnexa.Reproduction.Calving do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id

  schema "calvings" do
    field :sync_cursor, :integer
    field :calved_on, :date
    field :outcome, Ecto.Enum, values: [:live, :stillborn, :died], default: :live
    field :calf_sex, Ecto.Enum, values: [:female, :male]
    field :notes, :string
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :animal, Dairnexa.Herd.Animal
    belongs_to :insemination, Dairnexa.Reproduction.Insemination
    belongs_to :calf, Dairnexa.Herd.Animal

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(calving, attrs) do
    calving
    |> cast(attrs, [
      :id,
      :animal_id,
      :insemination_id,
      :calf_id,
      :calved_on,
      :outcome,
      :calf_sex,
      :notes
    ])
    |> validate_required([:id, :farm_id, :animal_id, :calved_on])
  end
end

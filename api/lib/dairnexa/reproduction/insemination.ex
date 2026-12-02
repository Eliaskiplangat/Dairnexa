defmodule Dairnexa.Reproduction.Insemination do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id

  schema "inseminations" do
    field :sync_cursor, :integer
    field :inseminated_on, :date
    field :method, Ecto.Enum, values: [:ai, :bull]
    field :sire, :string
    field :technician, :string
    field :notes, :string
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :animal, Dairnexa.Herd.Animal

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(insemination, attrs) do
    insemination
    |> cast(attrs, [:id, :animal_id, :inseminated_on, :method, :sire, :technician, :notes])
    |> validate_required([:id, :farm_id, :animal_id, :inseminated_on, :method])
  end
end

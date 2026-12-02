defmodule Dairnexa.Milk do
  import Ecto.Query
  alias Dairnexa.{Herd, Repo}
  alias Dairnexa.Milk.MilkRecord

  @doc """
  Records milk for a cow (animal_id set) or the whole herd (animal_id nil).
  Idempotent on `id`, so a phone retrying an upload never creates duplicates.
  """
  def record_milk(farm_id, attrs) do
    %MilkRecord{farm_id: farm_id}
    |> MilkRecord.changeset(attrs)
    |> check_animal_in_farm(farm_id)
    |> Repo.insert(on_conflict: :nothing, conflict_target: :id)
  end

  def get_record(farm_id, id) do
    from(m in MilkRecord, where: m.farm_id == ^farm_id and m.id == ^id and is_nil(m.deleted_at))
    |> Repo.one()
  end

  @doc "Corrects a record (wrong litres, wrong session...). The id never changes."
  def update_record(%MilkRecord{} = record, attrs) do
    record
    |> MilkRecord.changeset(Map.drop(attrs, ["id", :id]))
    |> check_animal_in_farm(record.farm_id)
    |> Repo.update()
  end

  @doc "Soft delete, so history is kept and the deletion can sync."
  def delete_record(%MilkRecord{} = record) do
    record
    |> Ecto.Changeset.change(deleted_at: DateTime.utc_now())
    |> Repo.update()
  end

  def list_records(farm_id, date) do
    from(m in MilkRecord,
      where: m.farm_id == ^farm_id and m.recorded_on == ^date and is_nil(m.deleted_at),
      order_by: [m.session, m.inserted_at]
    )
    |> Repo.all()
  end

  def daily_total(farm_id, date) do
    total =
      from(m in MilkRecord,
        where: m.farm_id == ^farm_id and m.recorded_on == ^date and is_nil(m.deleted_at),
        select: sum(m.litres)
      )
      |> Repo.one()

    total || Decimal.new(0)
  end

  defp check_animal_in_farm(%{valid?: true} = changeset, farm_id) do
    case Ecto.Changeset.get_field(changeset, :animal_id) do
      nil ->
        changeset

      animal_id ->
        if Herd.animal_in_farm?(farm_id, animal_id) do
          changeset
        else
          Ecto.Changeset.add_error(changeset, :animal_id, "does not belong to this farm")
        end
    end
  end

  defp check_animal_in_farm(changeset, _farm_id), do: changeset
end

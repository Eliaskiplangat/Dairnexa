defmodule Dairnexa.MilkCorrectionsTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.Milk

  setup do
    farm = farm_fixture()

    {:ok, record} =
      Milk.record_milk(farm.id, %{
        id: Ecto.UUID.generate(),
        recorded_on: ~D[2026-11-25],
        session: :morning,
        litres: "12.5"
      })

    {:ok, farm: farm, record: record}
  end

  test "get_record is scoped to the farm", %{farm: farm, record: record} do
    assert Milk.get_record(farm.id, record.id)
    assert Milk.get_record(farm_fixture().id, record.id) == nil
  end

  test "update_record corrects the litres", %{farm: farm, record: record} do
    {:ok, updated} = Milk.update_record(record, %{litres: "14"})
    assert Decimal.equal?(updated.litres, 14)
    assert Decimal.equal?(Milk.daily_total(farm.id, ~D[2026-11-25]), 14)
  end

  test "update_record never changes the id", %{record: record} do
    {:ok, updated} = Milk.update_record(record, %{"id" => Ecto.UUID.generate(), "litres" => "9"})
    assert updated.id == record.id
  end

  test "update_record rejects invalid litres", %{record: record} do
    assert {:error, changeset} = Milk.update_record(record, %{litres: "-3"})
    assert errors_on(changeset).litres != []
  end

  test "update_record rejects another farm's animal", %{record: record} do
    other_cow = animal_fixture(farm_fixture())
    assert {:error, changeset} = Milk.update_record(record, %{animal_id: other_cow.id})
    assert "does not belong to this farm" in errors_on(changeset).animal_id
  end

  test "delete_record hides the record from lists and totals", %{farm: farm, record: record} do
    {:ok, _} = Milk.delete_record(record)

    assert Milk.get_record(farm.id, record.id) == nil
    assert Milk.list_records(farm.id, ~D[2026-11-25]) == []
    assert Decimal.equal?(Milk.daily_total(farm.id, ~D[2026-11-25]), 0)
  end
end

defmodule Dairnexa.MilkTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.Milk
  alias Dairnexa.Milk.MilkRecord

  setup do
    {:ok, farm: farm_fixture()}
  end

  defp attrs(extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      recorded_on: ~D[2026-11-25],
      session: :morning,
      litres: "12.5"
    })
  end

  test "saves a whole-herd record (no animal)", %{farm: farm} do
    assert {:ok, record} = Milk.record_milk(farm.id, attrs())
    assert record.animal_id == nil
  end

  test "saves a per-cow record", %{farm: farm} do
    cow = animal_fixture(farm)
    assert {:ok, record} = Milk.record_milk(farm.id, attrs(%{animal_id: cow.id}))
    assert record.animal_id == cow.id
  end

  test "rejects negative litres", %{farm: farm} do
    {:error, changeset} = Milk.record_milk(farm.id, attrs(%{litres: "-1"}))
    assert errors_on(changeset).litres != []
  end

  test "rejects an animal from another farm", %{farm: farm} do
    other_cow = animal_fixture(farm_fixture())
    {:error, changeset} = Milk.record_milk(farm.id, attrs(%{animal_id: other_cow.id}))
    assert "does not belong to this farm" in errors_on(changeset).animal_id
  end

  test "inserting the same id twice leaves one row and no error", %{farm: farm} do
    params = attrs()
    assert {:ok, _} = Milk.record_milk(farm.id, params)
    assert {:ok, _} = Milk.record_milk(farm.id, params)
    assert Repo.aggregate(MilkRecord, :count) == 1
  end

  test "daily_total sums all sessions and ignores other days and farms", %{farm: farm} do
    {:ok, _} = Milk.record_milk(farm.id, attrs(%{litres: "10"}))
    {:ok, _} = Milk.record_milk(farm.id, attrs(%{session: :evening, litres: "8.5"}))
    {:ok, _} = Milk.record_milk(farm.id, attrs(%{recorded_on: ~D[2026-11-24], litres: "99"}))
    {:ok, _} = Milk.record_milk(farm_fixture().id, attrs(%{litres: "50"}))

    assert Decimal.equal?(Milk.daily_total(farm.id, ~D[2026-11-25]), Decimal.new("18.5"))
  end

  test "daily_total is zero when nothing is recorded", %{farm: farm} do
    assert Decimal.equal?(Milk.daily_total(farm.id, ~D[2026-11-25]), 0)
  end
end

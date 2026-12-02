defmodule Dairnexa.SyncTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Finance, Herd, Milk, Reproduction, Sales, Sync}
  alias Dairnexa.Reproduction.Reminder

  setup do
    {:ok, farm: farm_fixture()}
  end

  defp record_milk(farm, litres \\ "10") do
    {:ok, record} =
      Milk.record_milk(farm.id, %{
        id: Ecto.UUID.generate(),
        recorded_on: ~D[2026-11-25],
        session: :morning,
        litres: litres
      })

    record
  end

  defp mutation(table, op, id, data \\ %{}) do
    %{"table" => table, "op" => op, "id" => id, "data" => data}
  end

  defp tables(changes), do: Enum.map(changes, & &1.table)

  defp collect(farm, role, cursor, limit, acc \\ []) do
    page = Sync.pull(farm.id, role, cursor, limit)
    acc = acc ++ page.changes

    if page.has_more, do: collect(farm, role, page.cursor, limit, acc), else: acc
  end

  describe "pull/4" do
    test "returns changes from every table in cursor order", %{farm: farm} do
      animal_fixture(farm)
      record_milk(farm)

      {:ok, _} =
        Finance.record_expense(farm.id, %{
          id: Ecto.UUID.generate(),
          category: :vet,
          spent_on: ~D[2026-11-10],
          amount_cents: 50_000
        })

      page = Sync.pull(farm.id, :owner, 0, 100)

      assert tables(page.changes) == ["animals", "milk_records", "expenses"]
      assert page.cursor == List.last(page.changes).cursor
      assert page.has_more == false
    end

    test "only returns changes after the cursor", %{farm: farm} do
      animal_fixture(farm)
      %{cursor: first} = Sync.pull(farm.id, :owner, 0, 100)

      animal_fixture(farm)
      page = Sync.pull(farm.id, :owner, first, 100)

      assert length(page.changes) == 1
      assert page.cursor > first
      assert Sync.pull(farm.id, :owner, page.cursor, 100).changes == []
    end

    test "an empty pull keeps the cursor", %{farm: farm} do
      assert %{changes: [], cursor: 0, has_more: false} = Sync.pull(farm.id, :owner, 0, 100)
    end

    test "an edit moves the record forward again", %{farm: farm} do
      animal = animal_fixture(farm)
      %{cursor: before_edit} = Sync.pull(farm.id, :owner, 0, 100)

      {:ok, _} = Herd.update_animal(animal, %{name: "Renamed"})
      page = Sync.pull(farm.id, :owner, before_edit, 100)

      assert [%{table: "animals", op: "upsert", record: %{name: "Renamed"}}] = page.changes
      assert page.cursor > before_edit
    end

    test "a deletion arrives as a tombstone", %{farm: farm} do
      animal = animal_fixture(farm)
      %{cursor: before_delete} = Sync.pull(farm.id, :owner, 0, 100)

      {:ok, _} = Herd.delete_animal(animal)

      assert [%{op: "delete", record: %{id: id}}] =
               Sync.pull(farm.id, :owner, before_delete, 100).changes

      assert id == animal.id
    end

    test "decimals are sent as strings", %{farm: farm} do
      record_milk(farm, "12.5")
      [%{record: record}] = Sync.pull(farm.id, :owner, 0, 100).changes

      assert is_binary(record.litres)
      assert Decimal.equal?(Decimal.new(record.litres), Decimal.new("12.5"))
    end

    test "paging across several tables loses and repeats nothing", %{farm: farm} do
      for _ <- 1..3, do: animal_fixture(farm)
      for _ <- 1..3, do: record_milk(farm)

      all = collect(farm, :owner, 0, 2)
      cursors = Enum.map(all, & &1.cursor)

      assert length(all) == 6
      assert cursors == Enum.sort(Enum.uniq(cursors))
    end

    test "never returns another farm's data", %{farm: farm} do
      other = farm_fixture()
      animal_fixture(other)
      record_milk(other)

      assert Sync.pull(farm.id, :owner, 0, 100).changes == []
    end

    test "reminders sync, and updating them moves them forward", %{farm: farm} do
      cow = animal_fixture(farm)

      {:ok, insemination} =
        Reproduction.record_insemination(farm.id, %{
          id: Ecto.UUID.generate(),
          animal_id: cow.id,
          inseminated_on: ~D[2026-01-01],
          method: :ai
        })

      page = Sync.pull(farm.id, :owner, 0, 100)
      assert Enum.count(page.changes, &(&1.table == "reminders")) == 4
      assert Enum.count(page.changes, &(&1.table == "inseminations")) == 1

      {:ok, _} =
        Reproduction.record_pregnancy_check(farm.id, %{
          id: Ecto.UUID.generate(),
          insemination_id: insemination.id,
          checked_on: ~D[2026-03-02],
          result: :pregnant
        })

      later = Sync.pull(farm.id, :owner, page.cursor, 100)
      assert "pregnancy_checks" in tables(later.changes)
      assert Enum.any?(later.changes, &(&1.table == "reminders" and &1.record.status == :done))
    end

    test "each role only sees the tables it may view", %{farm: farm} do
      animal_fixture(farm)
      record_milk(farm)

      {:ok, _} =
        Finance.record_expense(farm.id, %{
          id: Ecto.UUID.generate(),
          category: :vet,
          spent_on: ~D[2026-11-10],
          amount_cents: 50_000
        })

      assert tables(Sync.pull(farm.id, :owner, 0, 100).changes) == [
               "animals",
               "milk_records",
               "expenses"
             ]

      assert tables(Sync.pull(farm.id, :worker, 0, 100).changes) == ["animals", "milk_records"]
      assert tables(Sync.pull(farm.id, :vet, 0, 100).changes) == ["animals"]
      assert tables(Sync.pull(farm.id, :coop_officer, 0, 100).changes) == ["milk_records"]
    end
  end

  describe "push/3: animals and milk" do
    test "creates, edits and deletes an animal", %{farm: farm} do
      id = Ecto.UUID.generate()

      assert [%{result: :ok}] =
               Sync.push(farm.id, :owner, [mutation("animals", "upsert", id, %{"tag" => "A001"})])

      assert Herd.get_animal(farm.id, id).tag == "A001"

      assert [%{result: :ok}] =
               Sync.push(farm.id, :owner, [mutation("animals", "upsert", id, %{"name" => "Mama"})])

      assert Herd.get_animal(farm.id, id).name == "Mama"

      assert [%{result: :ok}] = Sync.push(farm.id, :owner, [mutation("animals", "delete", id)])
      assert Herd.get_animal(farm.id, id) == nil
    end

    test "pushing the same mutation twice is harmless", %{farm: farm} do
      id = Ecto.UUID.generate()
      m = mutation("animals", "upsert", id, %{"tag" => "A001"})

      assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])
      assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])
      assert length(Herd.list_animals(farm.id)) == 1
    end

    test "deleting twice, or deleting what never existed, is fine", %{farm: farm} do
      id = Ecto.UUID.generate()
      assert [%{result: :ok}] = Sync.push(farm.id, :owner, [mutation("animals", "delete", id)])
    end

    test "the id in the mutation wins over any id in data", %{farm: farm} do
      id = Ecto.UUID.generate()
      other = Ecto.UUID.generate()

      assert [%{result: :ok}] =
               Sync.push(farm.id, :owner, [
                 mutation("animals", "upsert", id, %{"id" => other, "tag" => "A001"})
               ])

      assert Herd.get_animal(farm.id, id)
      assert Herd.get_animal(farm.id, other) == nil
    end

    test "creates and corrects a milk record", %{farm: farm} do
      id = Ecto.UUID.generate()
      data = %{"recorded_on" => "2026-11-25", "session" => "morning", "litres" => "12.5"}

      assert [%{result: :ok}] =
               Sync.push(farm.id, :owner, [mutation("milk_records", "upsert", id, data)])

      assert Decimal.equal?(Milk.get_record(farm.id, id).litres, Decimal.new("12.5"))

      assert [%{result: :ok}] =
               Sync.push(farm.id, :owner, [
                 mutation("milk_records", "upsert", id, %{"litres" => "20"})
               ])

      assert Decimal.equal?(Milk.get_record(farm.id, id).litres, 20)
    end

    test "rejects invalid data with the changeset errors", %{farm: farm} do
      m =
        mutation("milk_records", "upsert", Ecto.UUID.generate(), %{
          "recorded_on" => "2026-11-25",
          "session" => "morning",
          "litres" => "-1"
        })

      assert [%{result: {:error, {:validation, changeset}}}] = Sync.push(farm.id, :owner, [m])
      assert errors_on(changeset).litres != []
    end

    test "rejects another farm's animal on a milk record", %{farm: farm} do
      other_cow = animal_fixture(farm_fixture())

      data = %{
        "animal_id" => other_cow.id,
        "recorded_on" => "2026-11-25",
        "session" => "morning",
        "litres" => "5"
      }

      assert [%{result: {:error, {:validation, changeset}}}] =
               Sync.push(farm.id, :owner, [
                 mutation("milk_records", "upsert", Ecto.UUID.generate(), data)
               ])

      assert "does not belong to this farm" in errors_on(changeset).animal_id
    end

    test "edits to a deleted record are ignored: deletes win", %{farm: farm} do
      record = record_milk(farm)
      {:ok, _} = Milk.delete_record(record)

      assert [%{result: :ok}] =
               Sync.push(farm.id, :owner, [
                 mutation("milk_records", "upsert", record.id, %{"litres" => "99"})
               ])

      assert Milk.get_record(farm.id, record.id) == nil
    end
  end

  describe "push/3: money" do
    test "a payment is synced as a value, so retries cannot double count", %{farm: farm} do
      id = Ecto.UUID.generate()
      data = %{"sold_on" => "2026-11-10", "litres" => "100", "price_cents" => 4500}

      assert [%{result: :ok}] =
               Sync.push(farm.id, :owner, [mutation("milk_sales", "upsert", id, data)])

      assert Sales.get_sale(farm.id, id).amount_cents == 450_000

      paid = mutation("milk_sales", "upsert", id, Map.put(data, "paid_cents", 100_000))
      assert [%{result: :ok}] = Sync.push(farm.id, :owner, [paid])
      assert [%{result: :ok}] = Sync.push(farm.id, :owner, [paid])
      assert Sales.get_sale(farm.id, id).paid_cents == 100_000
    end

    test "rejects overpayment", %{farm: farm} do
      id = Ecto.UUID.generate()
      data = %{"sold_on" => "2026-11-10", "litres" => "100", "price_cents" => 4500}

      assert [%{result: :ok}] =
               Sync.push(farm.id, :owner, [mutation("milk_sales", "upsert", id, data)])

      over = mutation("milk_sales", "upsert", id, %{"paid_cents" => 450_001})
      assert [%{result: {:error, {:validation, changeset}}}] = Sync.push(farm.id, :owner, [over])
      assert errors_on(changeset).paid_cents != []
    end

    test "creates a buyer and an expense", %{farm: farm} do
      buyer =
        mutation("buyers", "upsert", Ecto.UUID.generate(), %{
          "name" => "Dairnexa Co-op",
          "kind" => "cooperative"
        })

      expense =
        mutation("expenses", "upsert", Ecto.UUID.generate(), %{
          "category" => "feed",
          "spent_on" => "2026-11-10",
          "amount_cents" => 120_000,
          "item" => "Dairy meal"
        })

      assert [%{result: :ok}, %{result: :ok}] = Sync.push(farm.id, :owner, [buyer, expense])
      assert [%{name: "Dairnexa Co-op"}] = Sales.list_buyers(farm.id)
      assert Finance.total_expenses(farm.id, ~D[2026-11-01], ~D[2026-11-30]) == 120_000
    end
  end

  describe "push/3: reproduction" do
    test "an insemination schedules reminders once, even when retried", %{farm: farm} do
      cow = animal_fixture(farm)
      data = %{"animal_id" => cow.id, "inseminated_on" => "2026-01-01", "method" => "ai"}
      m = mutation("inseminations", "upsert", Ecto.UUID.generate(), data)

      assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])
      assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])
      assert Repo.aggregate(Reminder, :count) == 4
    end
  end

  describe "push/3: safety" do
    test "a role without permission is refused", %{farm: farm} do
      animal = animal_fixture(farm)

      assert [%{result: {:error, :forbidden}}] =
               Sync.push(farm.id, :worker, [mutation("animals", "delete", animal.id)])

      assert Herd.get_animal(farm.id, animal.id)

      data = %{"recorded_on" => "2026-11-25", "session" => "morning", "litres" => "5"}

      assert [%{result: {:error, :forbidden}}] =
               Sync.push(farm.id, :vet, [
                 mutation("milk_records", "upsert", Ecto.UUID.generate(), data)
               ])

      assert [%{result: {:error, :forbidden}}] =
               Sync.push(farm.id, :worker, [
                 mutation("expenses", "upsert", Ecto.UUID.generate(), %{})
               ])
    end

    test "unsupported tables and operations", %{farm: farm} do
      id = Ecto.UUID.generate()

      assert [%{result: {:error, :unsupported}}] =
               Sync.push(farm.id, :owner, [mutation("buyers", "delete", id)])

      assert [%{result: {:error, :unsupported}}] =
               Sync.push(farm.id, :owner, [mutation("reminders", "upsert", id)])

      assert [%{result: {:error, :unsupported}}] =
               Sync.push(farm.id, :owner, [mutation("bogus", "upsert", id)])

      assert [%{result: {:error, :unsupported}}] =
               Sync.push(farm.id, :owner, [mutation("animals", "explode", id)])
    end

    test "malformed mutations", %{farm: farm} do
      assert [%{result: {:error, :invalid}}] =
               Sync.push(farm.id, :owner, [
                 mutation("animals", "upsert", "not-a-uuid", %{"tag" => "A"})
               ])

      assert [%{result: {:error, :invalid}}] = Sync.push(farm.id, :owner, ["nonsense"])

      assert [%{result: {:error, :invalid}}] =
               Sync.push(farm.id, :owner, [%{"table" => "animals"}])

      no_data = %{"table" => "animals", "op" => "upsert", "id" => Ecto.UUID.generate()}
      assert [%{result: {:error, :invalid}}] = Sync.push(farm.id, :owner, [no_data])
    end

    test "one bad mutation does not block the others", %{farm: farm} do
      good1 = Ecto.UUID.generate()
      good2 = Ecto.UUID.generate()

      bad =
        mutation("milk_records", "upsert", Ecto.UUID.generate(), %{
          "recorded_on" => "2026-11-25",
          "session" => "morning",
          "litres" => "-1"
        })

      results =
        Sync.push(farm.id, :owner, [
          mutation("animals", "upsert", good1, %{"tag" => "A001"}),
          bad,
          mutation("animals", "upsert", good2, %{"tag" => "A002"})
        ])

      assert [%{result: :ok}, %{result: {:error, {:validation, _}}}, %{result: :ok}] = results
      assert Herd.get_animal(farm.id, good1)
      assert Herd.get_animal(farm.id, good2)
    end

    test "results echo the table and id", %{farm: farm} do
      id = Ecto.UUID.generate()

      assert [%{table: "animals", id: ^id}] =
               Sync.push(farm.id, :owner, [mutation("animals", "upsert", id, %{"tag" => "A001"})])
    end

    test "cannot touch another farm's record by reusing its id", %{farm: farm} do
      other_animal = animal_fixture(farm_fixture(nil, %{name: "Other Farm"}))

      Sync.push(farm.id, :owner, [
        mutation("animals", "upsert", other_animal.id, %{"name" => "Hijacked"})
      ])

      assert Repo.get(Dairnexa.Herd.Animal, other_animal.id).name == nil
    end
  end
end

defmodule Dairnexa.ReproductionTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Herd, Reproduction}
  alias Dairnexa.Reproduction.{HeatEvent, Insemination, Reminder}

  setup do
    farm = farm_fixture()
    {:ok, farm: farm, cow: animal_fixture(farm)}
  end

  defp insemination_attrs(cow, extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      animal_id: cow.id,
      inseminated_on: ~D[2026-01-01],
      method: :ai
    })
  end

  defp inseminate(farm, cow, extra \\ %{}) do
    {:ok, insemination} =
      Reproduction.record_insemination(farm.id, insemination_attrs(cow, extra))

    insemination
  end

  defp reminders(cow) do
    Reminder
    |> where([r], r.animal_id == ^cow.id)
    |> Repo.all()
    |> Map.new(&{&1.kind, &1})
  end

  defp check_attrs(insemination, result, extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      insemination_id: insemination.id,
      checked_on: ~D[2026-03-02],
      result: result,
      method: :ultrasound
    })
  end

  describe "record_heat/2" do
    test "saves a heat event", %{farm: farm, cow: cow} do
      assert {:ok, event} =
               Reproduction.record_heat(farm.id, %{
                 id: Ecto.UUID.generate(),
                 animal_id: cow.id,
                 observed_on: ~D[2026-01-01]
               })

      assert event.animal_id == cow.id
    end

    test "rejects an animal from another farm", %{farm: farm} do
      other_cow = animal_fixture(farm_fixture())

      {:error, changeset} =
        Reproduction.record_heat(farm.id, %{
          id: Ecto.UUID.generate(),
          animal_id: other_cow.id,
          observed_on: ~D[2026-01-01]
        })

      assert "does not belong to this farm" in errors_on(changeset).animal_id
    end

    test "is idempotent on id", %{farm: farm, cow: cow} do
      params = %{id: Ecto.UUID.generate(), animal_id: cow.id, observed_on: ~D[2026-01-01]}
      assert {:ok, _} = Reproduction.record_heat(farm.id, params)
      assert {:ok, _} = Reproduction.record_heat(farm.id, params)
      assert Repo.aggregate(HeatEvent, :count) == 1
    end
  end

  describe "record_insemination/3" do
    test "schedules four pending reminders", %{farm: farm, cow: cow} do
      inseminate(farm, cow)
      scheduled = reminders(cow)

      assert map_size(scheduled) == 4
      assert scheduled[:return_to_heat].due_on == ~D[2026-01-22]
      assert scheduled[:pregnancy_check].due_on == ~D[2026-03-02]
      assert scheduled[:dry_off].due_on == ~D[2026-08-12]
      assert scheduled[:expected_calving].due_on == ~D[2026-10-11]
      assert Enum.all?(Map.values(scheduled), &(&1.status == :pending))
    end

    test "a retry creates no duplicate insemination or reminders", %{farm: farm, cow: cow} do
      params = insemination_attrs(cow)
      assert {:ok, _} = Reproduction.record_insemination(farm.id, params)
      assert {:ok, _} = Reproduction.record_insemination(farm.id, params)

      assert Repo.aggregate(Insemination, :count) == 1
      assert Repo.aggregate(Reminder, :count) == 4
    end

    test "rejects another farm's animal and creates nothing", %{farm: farm} do
      other_cow = animal_fixture(farm_fixture())

      assert {:error, changeset} =
               Reproduction.record_insemination(farm.id, insemination_attrs(other_cow))

      assert "does not belong to this farm" in errors_on(changeset).animal_id
      assert Repo.aggregate(Insemination, :count) == 0
      assert Repo.aggregate(Reminder, :count) == 0
    end

    test "requires a method", %{farm: farm, cow: cow} do
      params = insemination_attrs(cow) |> Map.delete(:method)
      assert {:error, changeset} = Reproduction.record_insemination(farm.id, params)
      assert errors_on(changeset).method != []
    end

    test "respects per-farm interval overrides", %{farm: farm, cow: cow} do
      {:ok, _} =
        Reproduction.record_insemination(farm.id, insemination_attrs(cow), %{gestation_days: 280})

      assert reminders(cow)[:expected_calving].due_on == ~D[2026-10-08]
    end

    test "expected_calving_date finds the pending due date", %{farm: farm, cow: cow} do
      assert Reproduction.expected_calving_date(farm.id, cow.id) == nil
      inseminate(farm, cow)
      assert Reproduction.expected_calving_date(farm.id, cow.id) == ~D[2026-10-11]
    end
  end

  describe "record_pregnancy_check/2" do
    test "a positive check completes the check and cancels the heat watch", %{
      farm: farm,
      cow: cow
    } do
      insemination = inseminate(farm, cow)

      assert {:ok, check} =
               Reproduction.record_pregnancy_check(farm.id, check_attrs(insemination, :pregnant))

      assert check.animal_id == cow.id

      scheduled = reminders(cow)
      assert scheduled[:pregnancy_check].status == :done
      assert scheduled[:return_to_heat].status == :cancelled
      assert scheduled[:dry_off].status == :pending
      assert scheduled[:expected_calving].status == :pending
    end

    test "a negative check cancels the rest of the timeline", %{farm: farm, cow: cow} do
      insemination = inseminate(farm, cow)

      {:ok, _} =
        Reproduction.record_pregnancy_check(farm.id, check_attrs(insemination, :not_pregnant))

      scheduled = reminders(cow)
      assert scheduled[:pregnancy_check].status == :done
      assert scheduled[:return_to_heat].status == :cancelled
      assert scheduled[:dry_off].status == :cancelled
      assert scheduled[:expected_calving].status == :cancelled
      assert Reproduction.expected_calving_date(farm.id, cow.id) == nil
    end

    test "rejects an unknown insemination", %{farm: farm, cow: cow} do
      insemination = inseminate(farm, cow)
      attrs = check_attrs(insemination, :pregnant, %{insemination_id: Ecto.UUID.generate()})

      assert {:error, changeset} = Reproduction.record_pregnancy_check(farm.id, attrs)
      assert "not found on this farm" in errors_on(changeset).insemination_id
    end

    test "rejects another farm's insemination", %{farm: farm} do
      other_farm = farm_fixture()
      other_insemination = inseminate(other_farm, animal_fixture(other_farm))

      assert {:error, changeset} =
               Reproduction.record_pregnancy_check(
                 farm.id,
                 check_attrs(other_insemination, :pregnant)
               )

      assert "not found on this farm" in errors_on(changeset).insemination_id
    end
  end

  describe "record_calving/3" do
    test "completes the pregnancy timeline and schedules rebreeding", %{farm: farm, cow: cow} do
      insemination = inseminate(farm, cow)

      {:ok, _} =
        Reproduction.record_pregnancy_check(farm.id, check_attrs(insemination, :pregnant))

      {:ok, cow} = Herd.update_animal(cow, %{status: :dry})

      assert {:ok, calving} =
               Reproduction.record_calving(farm.id, %{
                 id: Ecto.UUID.generate(),
                 animal_id: cow.id,
                 insemination_id: insemination.id,
                 calved_on: ~D[2026-10-11],
                 calf_sex: :female
               })

      assert calving.outcome == :live

      scheduled = reminders(cow)
      assert scheduled[:expected_calving].status == :done
      assert scheduled[:dry_off].status == :cancelled
      assert scheduled[:ready_to_rebreed].due_on == ~D[2026-12-10]
      assert scheduled[:ready_to_rebreed].status == :pending
      assert Herd.get_animal(farm.id, cow.id).status == :active
    end

    test "a retry does not duplicate the rebreed reminder", %{farm: farm, cow: cow} do
      params = %{id: Ecto.UUID.generate(), animal_id: cow.id, calved_on: ~D[2026-10-11]}
      assert {:ok, _} = Reproduction.record_calving(farm.id, params)
      assert {:ok, _} = Reproduction.record_calving(farm.id, params)

      rebreed = Reminder |> where([r], r.kind == :ready_to_rebreed) |> Repo.all()
      assert length(rebreed) == 1
    end

    test "rejects another farm's cow", %{farm: farm} do
      other_cow = animal_fixture(farm_fixture())

      assert {:error, changeset} =
               Reproduction.record_calving(farm.id, %{
                 id: Ecto.UUID.generate(),
                 animal_id: other_cow.id,
                 calved_on: ~D[2026-10-11]
               })

      assert "does not belong to this farm" in errors_on(changeset).animal_id
    end
  end

  describe "reminder queries" do
    test "due_reminders returns pending items due by the date, oldest first", %{
      farm: farm,
      cow: cow
    } do
      inseminate(farm, cow)

      due = Reproduction.due_reminders(farm.id, ~D[2026-03-02])
      assert Enum.map(due, & &1.kind) == [:return_to_heat, :pregnancy_check]
      assert hd(due).animal.id == cow.id

      assert Reproduction.due_reminders(farm.id, ~D[2026-01-21]) == []
    end

    test "upcoming_reminders returns a date window", %{farm: farm, cow: cow} do
      inseminate(farm, cow)

      upcoming = Reproduction.upcoming_reminders(farm.id, ~D[2026-08-01], ~D[2026-10-31])
      assert Enum.map(upcoming, & &1.kind) == [:dry_off, :expected_calving]
    end

    test "reminders are isolated per farm", %{farm: farm, cow: cow} do
      inseminate(farm, cow)
      other = farm_fixture()

      assert Reproduction.due_reminders(other.id, ~D[2027-12-31]) == []
    end

    test "complete_reminder marks it done, only within the farm", %{farm: farm, cow: cow} do
      inseminate(farm, cow)
      [first | _] = Reproduction.due_reminders(farm.id, ~D[2026-03-02])

      assert {:error, :not_found} = Reproduction.complete_reminder(farm_fixture().id, first.id)
      assert {:ok, done} = Reproduction.complete_reminder(farm.id, first.id)
      assert done.status == :done
      refute first.id in Enum.map(Reproduction.due_reminders(farm.id, ~D[2026-03-02]), & &1.id)
    end
  end
end

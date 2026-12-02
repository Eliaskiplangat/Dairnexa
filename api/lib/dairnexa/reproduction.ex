defmodule Dairnexa.Reproduction do
  @moduledoc """
  Heat events, inseminations, pregnancy checks and calvings, plus the
  reminders they generate. Every write is idempotent on the client-supplied
  `id`, so an offline phone can safely retry an upload.
  """

  import Ecto.Query
  alias Ecto.{Changeset, Multi}
  alias Dairnexa.{Herd, Repo}
  alias Dairnexa.Herd.Animal

  alias Dairnexa.Reproduction.{
    Calving,
    HeatEvent,
    Insemination,
    PregnancyCheck,
    Reminder,
    Timeline
  }

  # --- Heat ---

  def record_heat(farm_id, attrs) do
    %HeatEvent{farm_id: farm_id}
    |> HeatEvent.changeset(attrs)
    |> check_animal(farm_id, :animal_id)
    |> Repo.insert(on_conflict: :nothing, conflict_target: :id)
  end

  # --- Insemination (schedules reminders) ---

  @doc """
  Records an insemination and schedules its reminders: return to heat,
  pregnancy check, dry-off and expected calving. `intervals` can override the
  defaults per farm (see `Dairnexa.Reproduction.Timeline`).
  """
  def record_insemination(farm_id, attrs, intervals \\ %{}) do
    changeset =
      %Insemination{farm_id: farm_id}
      |> Insemination.changeset(attrs)
      |> check_animal(farm_id, :animal_id)

    Multi.new()
    |> Multi.insert(:insemination, changeset, on_conflict: :nothing, conflict_target: :id)
    |> Multi.run(:reminders, fn _repo, %{insemination: ins} ->
      schedule_insemination_reminders(ins, intervals)
    end)
    |> transaction_result(:insemination)
  end

  def get_insemination(_farm_id, nil), do: nil

  def get_insemination(farm_id, id) do
    from(i in Insemination,
      where: i.id == ^id and i.farm_id == ^farm_id and is_nil(i.deleted_at)
    )
    |> Repo.one()
  end

  def list_inseminations(farm_id, animal_id) do
    from(i in Insemination,
      where: i.farm_id == ^farm_id and i.animal_id == ^animal_id and is_nil(i.deleted_at),
      order_by: [desc: i.inseminated_on]
    )
    |> Repo.all()
  end

  # --- Pregnancy check ---

  @doc """
  Records a pregnancy check against an insemination. A positive result
  completes the check reminder and cancels the return-to-heat watch. A
  negative result cancels the whole pending timeline for that insemination.
  """
  def record_pregnancy_check(farm_id, attrs) do
    changeset = PregnancyCheck.changeset(%PregnancyCheck{farm_id: farm_id}, attrs)

    case get_insemination(farm_id, Changeset.get_field(changeset, :insemination_id)) do
      nil ->
        {:error, Changeset.add_error(changeset, :insemination_id, "not found on this farm")}

      insemination ->
        changeset = Changeset.put_change(changeset, :animal_id, insemination.animal_id)

        Multi.new()
        |> Multi.insert(:check, changeset, on_conflict: :nothing, conflict_target: :id)
        |> Multi.run(:reminders, fn _repo, %{check: check} ->
          update_reminders_after_check(insemination, check.result)
        end)
        |> transaction_result(:check)
    end
  end

  # --- Calving ---

  @doc """
  Records a calving. Completes the expected-calving reminder, cancels any
  pending dry-off, marks the cow active again and schedules a
  ready-to-rebreed reminder.
  """
  def record_calving(farm_id, attrs, intervals \\ %{}) do
    changeset =
      %Calving{farm_id: farm_id}
      |> Calving.changeset(attrs)
      |> check_animal(farm_id, :animal_id)
      |> check_animal(farm_id, :calf_id)

    Multi.new()
    |> Multi.insert(:calving, changeset, on_conflict: :nothing, conflict_target: :id)
    |> Multi.run(:reminders, fn _repo, %{calving: calving} ->
      after_calving(calving, intervals)
    end)
    |> transaction_result(:calving)
  end

  # --- Reminders ---

  @doc "Pending reminders due on or before `date`, oldest first."
  def due_reminders(farm_id, %Date{} = date) do
    from(r in Reminder,
      where: r.farm_id == ^farm_id and r.status == ^:pending and r.due_on <= ^date,
      order_by: [r.due_on, r.inserted_at],
      preload: :animal
    )
    |> Repo.all()
  end

  @doc "Pending reminders due between two dates (inclusive)."
  def upcoming_reminders(farm_id, %Date{} = start_date, %Date{} = end_date) do
    from(r in Reminder,
      where:
        r.farm_id == ^farm_id and r.status == ^:pending and r.due_on >= ^start_date and
          r.due_on <= ^end_date,
      order_by: [r.due_on, r.inserted_at],
      preload: :animal
    )
    |> Repo.all()
  end

  def complete_reminder(farm_id, reminder_id) do
    case Repo.get_by(Reminder, id: reminder_id, farm_id: farm_id) do
      nil -> {:error, :not_found}
      reminder -> reminder |> Changeset.change(status: :done) |> Repo.update()
    end
  end

  @doc "Expected calving date for a cow, or nil if she has no pending pregnancy."
  def expected_calving_date(farm_id, animal_id) do
    from(r in Reminder,
      where:
        r.farm_id == ^farm_id and r.animal_id == ^animal_id and
          r.kind == ^:expected_calving and r.status == ^:pending,
      order_by: [r.due_on],
      limit: 1,
      select: r.due_on
    )
    |> Repo.one()
  end

  # --- Internals ---

  defp schedule_insemination_reminders(%Insemination{} = ins, intervals) do
    entries =
      ins.inseminated_on
      |> Timeline.for_insemination(intervals)
      |> Enum.map(&reminder_entry(ins.farm_id, ins.animal_id, ins.id, &1))

    insert_reminders(entries)
  end

  defp update_reminders_after_check(insemination, :pregnant) do
    set_status(insemination.id, [:pregnancy_check], :done)
    set_status(insemination.id, [:return_to_heat], :cancelled)
    {:ok, :updated}
  end

  defp update_reminders_after_check(insemination, :not_pregnant) do
    set_status(insemination.id, [:pregnancy_check], :done)
    set_status(insemination.id, [:return_to_heat, :dry_off, :expected_calving], :cancelled)
    {:ok, :updated}
  end

  defp after_calving(%Calving{} = calving, intervals) do
    now = DateTime.utc_now()

    from(r in Reminder,
      where:
        r.animal_id == ^calving.animal_id and r.kind == ^:expected_calving and
          r.status == ^:pending
    )
    |> Repo.update_all(set: [status: :done, updated_at: now])

    from(r in Reminder,
      where: r.animal_id == ^calving.animal_id and r.kind == ^:dry_off and r.status == ^:pending
    )
    |> Repo.update_all(set: [status: :cancelled, updated_at: now])

    from(a in Animal, where: a.id == ^calving.animal_id and a.farm_id == ^calving.farm_id)
    |> Repo.update_all(set: [status: :active, updated_at: now])

    entry =
      reminder_entry(
        calving.farm_id,
        calving.animal_id,
        calving.id,
        Timeline.after_calving(calving.calved_on, intervals)
      )

    insert_reminders([entry])
  end

  defp set_status(source_id, kinds, status) do
    from(r in Reminder,
      where: r.source_id == ^source_id and r.kind in ^kinds and r.status == ^:pending
    )
    |> Repo.update_all(set: [status: status, updated_at: DateTime.utc_now()])
  end

  defp reminder_entry(farm_id, animal_id, source_id, %{kind: kind, due_on: due_on}) do
    now = DateTime.utc_now()

    %{
      id: Ecto.UUID.generate(),
      farm_id: farm_id,
      animal_id: animal_id,
      source_id: source_id,
      kind: kind,
      due_on: due_on,
      status: :pending,
      inserted_at: now,
      updated_at: now
    }
  end

  # (source_id, kind) is unique, so re-scheduling after a retry adds nothing.
  defp insert_reminders(entries) do
    {count, _} =
      Repo.insert_all(Reminder, entries,
        on_conflict: :nothing,
        conflict_target: [:source_id, :kind]
      )

    {:ok, count}
  end

  defp check_animal(%{valid?: true} = changeset, farm_id, field) do
    case Changeset.get_field(changeset, field) do
      nil ->
        changeset

      animal_id ->
        if Herd.animal_in_farm?(farm_id, animal_id) do
          changeset
        else
          Changeset.add_error(changeset, field, "does not belong to this farm")
        end
    end
  end

  defp check_animal(changeset, _farm_id, _field), do: changeset

  defp transaction_result(multi, key) do
    case Repo.transaction(multi) do
      {:ok, results} -> {:ok, Map.fetch!(results, key)}
      {:error, _step, changeset, _changes} -> {:error, changeset}
    end
  end
end

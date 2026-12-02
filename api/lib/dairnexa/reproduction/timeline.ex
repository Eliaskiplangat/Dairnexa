defmodule Dairnexa.Reproduction.Timeline do
  @moduledoc """
  Pure functions that turn an insemination or calving date into reminder dates.

  The intervals below are standard dairy-cattle figures and vary by breed, so
  they can be overridden per farm. Have a local vet confirm them before launch.
  """

  @defaults %{
    return_to_heat_days: 21,
    pregnancy_check_days: 60,
    gestation_days: 283,
    dry_off_days_before_calving: 60,
    rebreed_days_after_calving: 60
  }

  def defaults, do: @defaults

  @doc "Reminders for an insemination, sorted by due date."
  def for_insemination(%Date{} = inseminated_on, overrides \\ %{}) do
    i = intervals(overrides)
    expected_calving = Date.add(inseminated_on, i.gestation_days)

    [
      %{kind: :return_to_heat, due_on: Date.add(inseminated_on, i.return_to_heat_days)},
      %{kind: :pregnancy_check, due_on: Date.add(inseminated_on, i.pregnancy_check_days)},
      %{kind: :dry_off, due_on: Date.add(expected_calving, -i.dry_off_days_before_calving)},
      %{kind: :expected_calving, due_on: expected_calving}
    ]
    |> Enum.sort_by(& &1.due_on, Date)
  end

  @doc "The reminder for when a cow can be bred again after calving."
  def after_calving(%Date{} = calved_on, overrides \\ %{}) do
    i = intervals(overrides)
    %{kind: :ready_to_rebreed, due_on: Date.add(calved_on, i.rebreed_days_after_calving)}
  end

  defp intervals(overrides), do: Map.merge(@defaults, Map.new(overrides))
end

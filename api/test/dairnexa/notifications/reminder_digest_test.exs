defmodule Dairnexa.Notifications.ReminderDigestTest do
  use ExUnit.Case, async: true

  alias Dairnexa.Herd.Animal
  alias Dairnexa.Notifications.ReminderDigest
  alias Dairnexa.Reproduction.Reminder

  defp reminder(kind, tag, name \\ nil, due_on \\ ~D[2026-11-26]) do
    %Reminder{kind: kind, due_on: due_on, animal: %Animal{tag: tag, name: name}}
  end

  test "one reminder, in English" do
    text = ReminderDigest.build([reminder(:pregnancy_check, "A002", "Mama")], :en)
    assert text == "Dairnexa: Pregnancy check A002 Mama."
  end

  test "all requested languages render English",
    do:
      assert(
        ReminderDigest.build([reminder(:pregnancy_check, "A002", "Mama")], :fr) ==
          "Dairnexa: Pregnancy check A002 Mama."
      )

  test "an unknown language falls back to English" do
    assert ReminderDigest.build([reminder(:dry_off, "A001")], :fr) =~ "Dry off A001"
  end

  test "an animal without a name shows only its tag" do
    assert ReminderDigest.build([reminder(:dry_off, "A001")], :en) ==
             "Dairnexa: Dry off A001."
  end

  test "reminders are ordered by kind, then by due date" do
    text =
      ReminderDigest.build(
        [
          reminder(:dry_off, "A004"),
          reminder(:pregnancy_check, "A002", nil, ~D[2026-11-26]),
          reminder(:return_to_heat, "A001"),
          reminder(:pregnancy_check, "A003", nil, ~D[2026-11-24])
        ],
        :en
      )

    assert text ==
             "Dairnexa: Check for heat A001; Pregnancy check A003; Pregnancy check A002; Dry off A004."
  end

  test "a long list is cut to fit and says how many were left out" do
    reminders =
      for n <- 1..40,
          do: reminder(:return_to_heat, "A#{String.pad_leading("#{n}", 3, "0")}", "Cow")

    text = ReminderDigest.build(reminders, :en)
    shown = length(String.split(text, "Check for heat")) - 1
    [_, hidden] = Regex.run(~r/\+(\d+) more\. Open the app\.$/, text)

    assert String.length(text) <= 300
    assert shown >= 1
    assert shown + String.to_integer(hidden) == 40
  end

  test "the cut-off footer is in English" do
    reminders = for n <- 1..40, do: reminder(:return_to_heat, "A#{n}", "Cow")
    assert ReminderDigest.build(reminders, :fr) =~ ~r/\+\d+ more\. Open the app\.$/
  end
end

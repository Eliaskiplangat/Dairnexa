defmodule Cheboin.Notifications.ReminderDigest do
  @moduledoc """
  Builds the daily reminder text. Pure: no database, easy to test.

  One SMS segment is 160 characters, so a digest is kept to about two segments
  (300) and anything that does not fit becomes "+N more".

  NOTE: the Swahili wording should be reviewed by a native speaker (ideally a
  farmer or vet) before launch.
  """

  @kind_order [:return_to_heat, :pregnancy_check, :expected_calving, :dry_off, :ready_to_rebreed]

  @labels %{
    en: %{
      return_to_heat: "Check for heat",
      pregnancy_check: "Pregnancy check",
      expected_calving: "Calving due",
      dry_off: "Dry off",
      ready_to_rebreed: "Ready to breed"
    },
    sw: %{
      return_to_heat: "Angalia joto",
      pregnancy_check: "Kipimo cha mimba",
      expected_calving: "Kuzaa kunatarajiwa",
      dry_off: "Kausha maziwa",
      ready_to_rebreed: "Tayari kupandishwa"
    }
  }

  @header "Cheboin Dairy:"
  @footer_reserve 26

  @doc "Reminders must have their `animal` loaded."
  def build(reminders, language, max_chars \\ 300) do
    lang = if language in [:en, :sw], do: language, else: :en

    items =
      reminders
      |> Enum.sort_by(& &1.due_on, Date)
      |> Enum.sort_by(&rank(&1.kind))
      |> Enum.map(&item(&1, lang))

    full = compose(items)

    if String.length(full) <= max_chars do
      full
    else
      truncate(items, max_chars, lang)
    end
  end

  defp truncate(items, max_chars, lang) do
    budget = max_chars - @footer_reserve

    {shown, _length} =
      Enum.reduce_while(items, {[], String.length(@header)}, fn item, {acc, length} ->
        new_length = length + String.length(item) + 2

        if new_length <= budget or acc == [] do
          {:cont, {[item | acc], new_length}}
        else
          {:halt, {acc, length}}
        end
      end)

    shown = Enum.reverse(shown)

    case length(items) - length(shown) do
      0 -> compose(shown)
      hidden -> compose(shown) <> " " <> footer(hidden, lang)
    end
  end

  defp compose(items), do: @header <> " " <> Enum.join(items, "; ") <> "."

  defp footer(hidden, :sw), do: "+#{hidden} zaidi. Fungua programu."
  defp footer(hidden, _lang), do: "+#{hidden} more. Open the app."

  defp item(reminder, lang) do
    "#{@labels[lang][reminder.kind]} #{animal_label(reminder.animal)}"
  end

  defp animal_label(animal) do
    [animal.tag, animal.name]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" ")
  end

  defp rank(kind), do: Enum.find_index(@kind_order, &(&1 == kind)) || length(@kind_order)
end

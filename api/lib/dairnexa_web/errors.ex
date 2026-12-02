defmodule DairnexaWeb.Errors do
  @moduledoc "Turns Ecto changeset errors into a JSON-friendly map."

  def changeset_errors(%Ecto.Changeset{} = changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> printable()
      end)
    end)
  end

  defp printable(value) when is_binary(value) or is_number(value) or is_atom(value),
    do: to_string(value)

  defp printable(value), do: inspect(value)
end

defmodule DairnexaWeb.Params do
  @moduledoc "Parsing of dates, date ranges and months from query/body params."
  alias Dairnexa.Clock

  @doc "Reads an ISO date (YYYY-MM-DD) from params, or returns the default."
  def date(params, key, default) do
    case Map.get(params, key) do
      nil -> {:ok, default}
      value when is_binary(value) -> parse_iso(value, key)
      _ -> invalid_date(key)
    end
  end

  @doc "A from/to range. Defaults to the current month in Kenya."
  def range(params) do
    today = Clock.today()

    with {:ok, start_date} <- date(params, "from", Date.beginning_of_month(today)),
         {:ok, end_date} <- date(params, "to", Date.end_of_month(today)) do
      if Date.compare(start_date, end_date) == :gt do
        {:error, {:invalid, "to", "must not be before from"}}
      else
        {:ok, start_date, end_date}
      end
    end
  end

  @doc "A month as YYYY-MM or a full date. Defaults to the current month."
  def month(params) do
    case Map.get(params, "month") do
      nil ->
        {:ok, Clock.today()}

      value when is_binary(value) ->
        value = if Regex.match?(~r/^\d{4}-\d{2}$/, value), do: value <> "-01", else: value

        case Date.from_iso8601(value) do
          {:ok, date} -> {:ok, date}
          _ -> invalid_month()
        end

      _ ->
        invalid_month()
    end
  end

  defp parse_iso(value, key) do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      _ -> invalid_date(key)
    end
  end

  defp invalid_date(key), do: {:error, {:invalid, key, "must be in the format YYYY-MM-DD"}}
  defp invalid_month, do: {:error, {:invalid, "month", "must be in the format YYYY-MM"}}
end

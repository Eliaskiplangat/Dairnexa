defmodule DairnexaWeb.MilkController do
  use DairnexaWeb, :controller

  alias Dairnexa.{Clock, Milk}
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :view_milk when action in [:index]
  plug RequirePermission, :record_milk when action in [:create, :update]
  plug RequirePermission, :delete_milk when action in [:delete]

  @create_fields ~w(id animal_id recorded_on session litres notes)
  @update_fields ~w(animal_id recorded_on session litres notes)

  @doc "GET /milk?date=2026-11-25 (defaults to today in Kenya)"
  def index(conn, params) do
    with {:ok, date} <- parse_date(params["date"]) do
      farm_id = conn.assigns.farm_id

      json(conn, %{
        date: date,
        records: farm_id |> Milk.list_records(date) |> Enum.map(&record_json/1),
        total_litres: farm_id |> Milk.daily_total(date) |> Decimal.to_string(:normal)
      })
    end
  end

  def create(conn, params) do
    with {:ok, record} <- Milk.record_milk(conn.assigns.farm_id, Map.take(params, @create_fields)) do
      conn |> put_status(:created) |> json(%{record: record_json(record)})
    end
  end

  def update(conn, %{"id" => id} = params) do
    with {:ok, record} <- fetch(conn, id),
         {:ok, updated} <- Milk.update_record(record, Map.take(params, @update_fields)) do
      json(conn, %{record: record_json(updated)})
    end
  end

  def delete(conn, %{"id" => id}) do
    with {:ok, record} <- fetch(conn, id),
         {:ok, _} <- Milk.delete_record(record) do
      send_resp(conn, :no_content, "")
    end
  end

  defp fetch(conn, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         %Milk.MilkRecord{} = record <- Milk.get_record(conn.assigns.farm_id, uuid) do
      {:ok, record}
    else
      _ -> {:error, :not_found}
    end
  end

  defp parse_date(nil), do: {:ok, Clock.today()}

  defp parse_date(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, {:invalid, "date", "must be in the format YYYY-MM-DD"}}
    end
  end

  defp parse_date(_), do: {:error, {:invalid, "date", "must be in the format YYYY-MM-DD"}}

  defp record_json(record) do
    %{
      id: record.id,
      animal_id: record.animal_id,
      recorded_on: record.recorded_on,
      session: record.session,
      litres: Decimal.to_string(record.litres, :normal),
      notes: record.notes
    }
  end
end

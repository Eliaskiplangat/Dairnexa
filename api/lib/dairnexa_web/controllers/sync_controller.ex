defmodule DairnexaWeb.SyncController do
  use DairnexaWeb, :controller

  alias Dairnexa.Sync
  alias DairnexaWeb.Errors

  action_fallback DairnexaWeb.FallbackController

  @max_mutations 200
  @default_limit 200
  @max_limit 500
  @max_cursor 9_223_372_036_854_775_807

  # Permissions are checked per table inside Dairnexa.Sync, so a co-op officer
  # pulling gets milk records only and a vet never sees money.

  @doc "GET /sync/pull?cursor=0&limit=200"
  def pull(conn, params) do
    with {:ok, cursor} <- int(params, "cursor", 0, 0, @max_cursor),
         {:ok, limit} <- int(params, "limit", @default_limit, 1, @max_limit) do
      result = Sync.pull(conn.assigns.farm_id, conn.assigns.membership.role, cursor, limit)

      json(conn, %{
        changes: result.changes,
        cursor: result.cursor,
        has_more: result.has_more
      })
    end
  end

  @doc "POST /sync/push with {mutations: [...]}. Always 200; each result has its own status."
  def push(conn, %{"mutations" => mutations})
      when is_list(mutations) and length(mutations) <= @max_mutations do
    results = Sync.push(conn.assigns.farm_id, conn.assigns.membership.role, mutations)
    json(conn, %{results: Enum.map(results, &result_json/1)})
  end

  def push(_conn, _params) do
    {:error, {:invalid, "mutations", "must be a list of at most #{@max_mutations} mutations"}}
  end

  defp result_json(%{table: table, id: id, result: :ok}) do
    %{table: table, id: id, status: "ok"}
  end

  defp result_json(%{table: table, id: id, result: {:error, {:validation, changeset}}}) do
    %{
      table: table,
      id: id,
      status: "error",
      code: "validation",
      errors: Errors.changeset_errors(changeset)
    }
  end

  defp result_json(%{table: table, id: id, result: {:error, code}}) do
    %{table: table, id: id, status: "error", code: to_string(code)}
  end

  defp int(params, key, default, min, max) do
    case Map.get(params, key) do
      nil -> {:ok, default}
      value when is_integer(value) -> within(value, key, min, max)
      value when is_binary(value) -> parse_int(value, key, min, max)
      _ -> invalid_int(key, min, max)
    end
  end

  defp parse_int(value, key, min, max) do
    case Integer.parse(value) do
      {number, ""} -> within(number, key, min, max)
      _ -> invalid_int(key, min, max)
    end
  end

  defp within(number, _key, min, max) when number >= min and number <= max, do: {:ok, number}
  defp within(_number, key, min, max), do: invalid_int(key, min, max)

  defp invalid_int(key, min, @max_cursor),
    do: {:error, {:invalid, key, "must be an integer of at least #{min}"}}

  defp invalid_int(key, min, max),
    do: {:error, {:invalid, key, "must be an integer between #{min} and #{max}"}}
end

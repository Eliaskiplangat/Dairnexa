defmodule Dairnexa.Sync do
  @moduledoc """
  Offline sync. Phones push the changes they made offline and pull everything
  that changed since the last cursor they saw. See docs/sync-protocol.md.
  """

  import Ecto.Query
  alias Dairnexa.Accounts.Permissions
  alias Dairnexa.Repo
  alias Dairnexa.Sync.{Mutations, Registry}

  @doc """
  Changes after `cursor`, oldest first, at most `limit` of them, limited to the
  tables `role` may see. Pass the returned `cursor` back next time. Keep
  pulling while `has_more` is true.
  """
  def pull(farm_id, role, cursor, limit)
      when is_integer(cursor) and cursor >= 0 and is_integer(limit) and limit > 0 do
    # Each table returns limit + 1 rows. A table that has more than `limit`
    # rows pending is therefore never skipped over: the page ends at or
    # before that table's own last row, so no change is ever missed.
    rows =
      Registry.tables()
      |> Enum.filter(&Permissions.can?(role, &1.view))
      |> Enum.flat_map(&fetch(&1, farm_id, cursor, limit + 1))
      |> Enum.sort_by(& &1.cursor)

    page = Enum.take(rows, limit)

    %{
      changes: page,
      cursor: next_cursor(page, cursor),
      has_more: length(rows) > limit
    }
  end

  @doc "Applies pushed mutations in order. One failure never blocks the rest."
  def push(farm_id, role, mutations) when is_list(mutations) do
    Enum.map(mutations, fn mutation ->
      %{
        table: field(mutation, "table"),
        id: field(mutation, "id"),
        result: Mutations.run(farm_id, role, mutation)
      }
    end)
  end

  defp fetch(table, farm_id, cursor, limit) do
    schema = table.schema

    from(r in schema,
      where: r.farm_id == ^farm_id and r.sync_cursor > ^cursor,
      order_by: r.sync_cursor,
      limit: ^limit
    )
    |> Repo.all()
    |> Enum.map(&change(table, &1))
  end

  defp change(table, row) do
    %{
      table: table.name,
      op: if(Map.get(row, :deleted_at), do: "delete", else: "upsert"),
      cursor: row.sync_cursor,
      record: serialize(row, table.fields)
    }
  end

  defp serialize(row, fields) do
    row
    |> Map.take(fields)
    |> Map.new(fn
      {key, %Decimal{} = value} -> {key, Decimal.to_string(value, :normal)}
      {key, value} -> {key, value}
    end)
  end

  defp next_cursor([], cursor), do: cursor
  defp next_cursor(page, _cursor), do: List.last(page).cursor

  defp field(mutation, key) when is_map(mutation), do: Map.get(mutation, key)
  defp field(_mutation, _key), do: nil
end

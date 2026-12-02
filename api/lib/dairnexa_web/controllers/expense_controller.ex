defmodule DairnexaWeb.ExpenseController do
  use DairnexaWeb, :controller

  alias Dairnexa.Finance
  alias DairnexaWeb.Params
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :view_money when action in [:index]
  plug RequirePermission, :manage_money when action in [:create, :create_feed, :delete]

  @create_fields ~w(id category spent_on amount_cents description item quantity unit)

  @doc "GET /expenses?from=&to= (defaults to this month)"
  def index(conn, params) do
    with {:ok, start_date, end_date} <- Params.range(params) do
      farm_id = conn.assigns.farm_id

      json(conn, %{
        from: start_date,
        to: end_date,
        expenses:
          farm_id |> Finance.list_expenses(start_date, end_date) |> Enum.map(&expense_json/1),
        total_cents: Finance.total_expenses(farm_id, start_date, end_date),
        by_category: Finance.expenses_by_category(farm_id, start_date, end_date)
      })
    end
  end

  def create(conn, params) do
    with {:ok, expense} <-
           Finance.record_expense(conn.assigns.farm_id, Map.take(params, @create_fields)) do
      conn |> put_status(:created) |> json(%{expense: expense_json(expense)})
    end
  end

  @doc "POST /feed-purchases: always recorded in the feed category."
  def create_feed(conn, params) do
    with {:ok, expense} <-
           Finance.record_feed_purchase(conn.assigns.farm_id, Map.take(params, @create_fields)) do
      conn |> put_status(:created) |> json(%{expense: expense_json(expense)})
    end
  end

  def delete(conn, %{"id" => id}) do
    with {:ok, expense} <- fetch(conn, id),
         {:ok, _} <- Finance.delete_expense(expense) do
      send_resp(conn, :no_content, "")
    end
  end

  defp fetch(conn, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         %Finance.Expense{} = expense <- Finance.get_expense(conn.assigns.farm_id, uuid) do
      {:ok, expense}
    else
      _ -> {:error, :not_found}
    end
  end

  defp expense_json(expense) do
    %{
      id: expense.id,
      category: expense.category,
      spent_on: expense.spent_on,
      amount_cents: expense.amount_cents,
      description: expense.description,
      item: expense.item,
      quantity: expense.quantity && Decimal.to_string(expense.quantity, :normal),
      unit: expense.unit
    }
  end
end

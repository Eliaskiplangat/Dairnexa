defmodule CheboinWeb.BudgetController do
  use CheboinWeb, :controller

  alias Cheboin.Finance
  alias CheboinWeb.Params
  alias CheboinWeb.Plugs.RequirePermission

  action_fallback CheboinWeb.FallbackController

  plug RequirePermission, :view_money when action in [:show]
  plug RequirePermission, :manage_money when action in [:upsert]

  @doc "GET /budgets?month=2026-11: planned vs actual per category"
  def show(conn, params) do
    with {:ok, month} <- Params.month(params) do
      json(conn, %{
        month: Date.beginning_of_month(month),
        categories: Finance.budget_vs_actual(conn.assigns.farm_id, month)
      })
    end
  end

  @doc "PUT /budgets with month, category, planned_cents: sets or replaces"
  def upsert(conn, params) do
    with {:ok, month} <- Params.month(params),
         attrs = params |> Map.take(~w(category planned_cents)) |> Map.put("month", month),
         {:ok, budget} <- Finance.set_budget(conn.assigns.farm_id, attrs) do
      json(conn, %{
        budget: %{
          month: budget.month,
          category: budget.category,
          planned_cents: budget.planned_cents
        }
      })
    end
  end
end

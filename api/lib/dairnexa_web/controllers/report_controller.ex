defmodule DairnexaWeb.ReportController do
  use DairnexaWeb, :controller

  alias Dairnexa.Reports
  alias DairnexaWeb.Params
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :view_money

  @doc "GET /reports/monthly?month=2026-11"
  def monthly(conn, params) do
    with {:ok, month} <- Params.month(params) do
      summary = Reports.monthly_summary(conn.assigns.farm_id, month)

      json(conn, %{
        report: %{
          month: summary.month,
          litres_produced: decimal(summary.litres_produced),
          litres_sold: decimal(summary.litres_sold),
          income_cents: summary.income_cents,
          expenses_cents: summary.expenses_cents,
          profit_cents: summary.profit_cents,
          feed_cost_cents: summary.feed_cost_cents,
          feed_cost_per_litre_cents:
            summary.feed_cost_per_litre_cents && decimal(summary.feed_cost_per_litre_cents)
        }
      })
    end
  end

  defp decimal(value), do: Decimal.to_string(value, :normal)
end

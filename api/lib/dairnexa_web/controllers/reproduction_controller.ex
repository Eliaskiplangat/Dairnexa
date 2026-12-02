defmodule DairnexaWeb.ReproductionController do
  use DairnexaWeb, :controller

  alias Dairnexa.Reproduction
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :record_reproduction

  @heat_fields ~w(id animal_id observed_on notes)
  @insemination_fields ~w(id animal_id inseminated_on method sire technician notes)
  @check_fields ~w(id insemination_id checked_on result method)
  @calving_fields ~w(id animal_id insemination_id calf_id calved_on outcome calf_sex notes)

  def heat(conn, params) do
    with {:ok, event} <-
           Reproduction.record_heat(conn.assigns.farm_id, Map.take(params, @heat_fields)) do
      conn
      |> put_status(:created)
      |> json(%{
        heat_event: %{
          id: event.id,
          animal_id: event.animal_id,
          observed_on: event.observed_on,
          notes: event.notes
        }
      })
    end
  end

  @doc "Recording an insemination also schedules its reminders."
  def insemination(conn, params) do
    farm_id = conn.assigns.farm_id

    with {:ok, ins} <-
           Reproduction.record_insemination(farm_id, Map.take(params, @insemination_fields)) do
      conn
      |> put_status(:created)
      |> json(%{
        insemination: %{
          id: ins.id,
          animal_id: ins.animal_id,
          inseminated_on: ins.inseminated_on,
          method: ins.method,
          sire: ins.sire,
          technician: ins.technician,
          notes: ins.notes,
          expected_calving_on: Reproduction.expected_calving_date(farm_id, ins.animal_id)
        }
      })
    end
  end

  def pregnancy_check(conn, params) do
    with {:ok, check} <-
           Reproduction.record_pregnancy_check(
             conn.assigns.farm_id,
             Map.take(params, @check_fields)
           ) do
      conn
      |> put_status(:created)
      |> json(%{
        pregnancy_check: %{
          id: check.id,
          animal_id: check.animal_id,
          insemination_id: check.insemination_id,
          checked_on: check.checked_on,
          result: check.result,
          method: check.method
        }
      })
    end
  end

  def calving(conn, params) do
    with {:ok, calving} <-
           Reproduction.record_calving(conn.assigns.farm_id, Map.take(params, @calving_fields)) do
      conn
      |> put_status(:created)
      |> json(%{
        calving: %{
          id: calving.id,
          animal_id: calving.animal_id,
          insemination_id: calving.insemination_id,
          calf_id: calving.calf_id,
          calved_on: calving.calved_on,
          outcome: calving.outcome,
          calf_sex: calving.calf_sex,
          notes: calving.notes
        }
      })
    end
  end
end

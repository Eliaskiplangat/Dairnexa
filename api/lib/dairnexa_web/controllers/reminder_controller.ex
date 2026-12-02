defmodule DairnexaWeb.ReminderController do
  use DairnexaWeb, :controller

  alias Dairnexa.{Clock, Reproduction}
  alias DairnexaWeb.Params
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :view_reproduction when action in [:index]
  plug RequirePermission, :record_reproduction when action in [:complete]

  @doc """
  GET /reminders?until=YYYY-MM-DD

  Pending reminders due on or before `until`, which includes anything overdue.
  Defaults to the next 14 days.
  """
  def index(conn, params) do
    with {:ok, until} <- Params.date(params, "until", Date.add(Clock.today(), 14)) do
      reminders = Reproduction.due_reminders(conn.assigns.farm_id, until)

      json(conn, %{
        until: until,
        reminders:
          Enum.map(reminders, fn reminder ->
            Map.put(reminder_json(reminder), :animal, %{
              id: reminder.animal.id,
              tag: reminder.animal.tag,
              name: reminder.animal.name
            })
          end)
      })
    end
  end

  def complete(conn, %{"id" => id}) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, reminder} <- Reproduction.complete_reminder(conn.assigns.farm_id, uuid) do
      json(conn, %{reminder: reminder_json(reminder)})
    else
      :error -> {:error, :not_found}
      other -> other
    end
  end

  defp reminder_json(reminder) do
    %{id: reminder.id, kind: reminder.kind, due_on: reminder.due_on, status: reminder.status}
  end
end

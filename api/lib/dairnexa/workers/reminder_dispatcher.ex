defmodule Dairnexa.Workers.ReminderDispatcher do
  @moduledoc """
  Runs every morning (see the cron schedule in config/config.exs). Queues one
  digest job per farm that has reminders waiting.
  """
  use Oban.Worker, queue: :default, max_attempts: 3

  alias Dairnexa.Clock
  alias Dairnexa.Notifications.Reminders
  alias Dairnexa.Workers.SendReminderDigest

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    today = Clock.today()

    for farm_id <- Reminders.farms_with_due(today) do
      %{farm_id: farm_id, date: Date.to_iso8601(today)}
      |> SendReminderDigest.new()
      |> Oban.insert()
    end

    :ok
  end
end

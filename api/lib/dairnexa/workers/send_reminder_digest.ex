defmodule Dairnexa.Workers.SendReminderDigest do
  @moduledoc "Texts one farm's owners their reminders. Retries on failure, never double-sends."
  use Oban.Worker,
    queue: :sms,
    max_attempts: 5,
    unique: [period: 86_400, keys: [:farm_id, :date]]

  alias Dairnexa.Notifications.Reminders

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"farm_id" => farm_id, "date" => date}}) do
    Reminders.send_digest(farm_id, Date.from_iso8601!(date))
  end
end

defmodule Mix.Tasks.Dairnexa.DispatchReminders do
  @shortdoc "Texts today's reminders now, instead of waiting for 8am"
  @moduledoc """
  Runs the daily reminder job immediately. Handy for trying it out locally:
  in development the texts are printed to the console.

      mix dairnexa.dispatch_reminders
  """
  use Mix.Task

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")

    :ok = Dairnexa.Workers.ReminderDispatcher.perform(%Oban.Job{args: %{}})
    result = Oban.drain_queue(queue: :sms)

    Mix.shell().info("Done: #{inspect(result)}")
  end
end

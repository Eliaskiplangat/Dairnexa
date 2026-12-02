defmodule Dairnexa.Notifications.Reminders do
  @moduledoc """
  Texts farm owners the reminders that are due. One digest per owner, at most
  once per set of reminders, and each reminder is stamped `notified_at` once
  everyone has been told.

  Included: pending reminders due today, or overdue by no more than 7 days.
  Older ones stay in the app but are not texted, so backfilled history never
  triggers a flood of messages.
  """

  import Ecto.Query
  alias Dairnexa.{Notifications, Repo}
  alias Dairnexa.Accounts.{Membership, User}
  alias Dairnexa.Notifications.ReminderDigest
  alias Dairnexa.Reproduction.Reminder

  @lookback_days 7

  @doc "Ids of farms that have reminders waiting to be texted."
  def farms_with_due(%Date{} = today) do
    today
    |> due_unnotified_query()
    |> select([r], r.farm_id)
    |> distinct(true)
    |> Repo.all()
  end

  def due_unnotified(farm_id, %Date{} = today) do
    today
    |> due_unnotified_query()
    |> where([r], r.farm_id == ^farm_id)
    |> order_by([r], [r.due_on, r.inserted_at])
    |> preload(:animal)
    |> Repo.all()
  end

  @doc """
  Texts the farm's owners. Returns `:ok` (also when there is nothing to send)
  or `{:error, reason}` so the job can retry. A retry skips owners who already
  received the same digest.
  """
  def send_digest(farm_id, %Date{} = today) do
    reminders = due_unnotified(farm_id, today)
    recipients = owners(farm_id)

    if reminders == [] or recipients == [] do
      :ok
    else
      results = Enum.map(recipients, &deliver(&1, farm_id, reminders))

      case Enum.find(results, &match?({:error, _}, &1)) do
        nil ->
          mark_notified(reminders)
          :ok

        {:error, _reason} = error ->
          error
      end
    end
  end

  defp deliver(user, farm_id, reminders) do
    Notifications.deliver_once(%{
      farm_id: farm_id,
      user_id: user.id,
      phone: user.phone,
      kind: "reminder_digest",
      dedupe_key: dedupe_key(user, reminders),
      body: ReminderDigest.build(reminders, user.language)
    })
  end

  # Same person + same set of reminders = same key, so the same digest is
  # never sent twice, whatever day a retry happens on.
  defp dedupe_key(user, reminders) do
    hash =
      reminders
      |> Enum.map(& &1.id)
      |> Enum.sort()
      |> Enum.join(",")
      |> then(&:crypto.hash(:sha256, &1))
      |> Base.encode16(case: :lower)
      |> binary_part(0, 16)

    "reminder_digest:#{user.id}:#{hash}"
  end

  defp owners(farm_id) do
    from(u in User,
      join: m in Membership,
      on: m.user_id == u.id,
      where: m.farm_id == ^farm_id and m.role == ^:owner,
      select: u
    )
    |> Repo.all()
  end

  defp mark_notified(reminders) do
    ids = Enum.map(reminders, & &1.id)
    now = DateTime.utc_now()

    from(r in Reminder, where: r.id in ^ids)
    |> Repo.update_all(set: [notified_at: now, updated_at: now])
  end

  defp due_unnotified_query(today) do
    oldest = Date.add(today, -@lookback_days)

    from(r in Reminder,
      where:
        r.status == ^:pending and is_nil(r.notified_at) and r.due_on <= ^today and
          r.due_on >= ^oldest
    )
  end
end

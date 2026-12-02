defmodule Dairnexa.Notifications do
  @moduledoc """
  Sends SMS through whichever adapter is configured.

  `send_sms/2` just sends (used for login codes, which are never logged).
  `deliver_once/1` sends at most once per `dedupe_key` and keeps a log, so a
  retried job can never text the same person twice.
  """

  alias Dairnexa.Repo
  alias Dairnexa.Notifications.SmsDelivery

  def send_sms(phone, body), do: adapter().send_sms(phone, body)

  @doc """
  Sends once per `dedupe_key`. Returns `{:ok, :sent}`, `{:ok, :already_sent}`,
  or `{:error, reason}`. A failed attempt is logged and may be retried later
  with the same key.

  Required: `:phone`, `:body`, `:kind`, `:dedupe_key`. Optional: `:farm_id`, `:user_id`.
  """
  def deliver_once(%{phone: _, body: _, kind: _, dedupe_key: key} = attrs) do
    case Repo.get_by(SmsDelivery, dedupe_key: key) do
      %SmsDelivery{status: :sent} -> {:ok, :already_sent}
      _failed_or_missing -> attempt(attrs)
    end
  end

  defp attempt(attrs) do
    result = send_sms(attrs.phone, attrs.body)
    now = DateTime.utc_now()

    {status, error, sent_at} =
      case result do
        :ok -> {:sent, nil, now}
        {:error, reason} -> {:failed, reason |> inspect() |> String.slice(0, 250), nil}
      end

    Repo.insert!(
      %SmsDelivery{
        farm_id: attrs[:farm_id],
        user_id: attrs[:user_id],
        phone: attrs.phone,
        kind: attrs.kind,
        dedupe_key: attrs.dedupe_key,
        body: attrs.body,
        status: status,
        error: error,
        sent_at: sent_at
      },
      on_conflict: {:replace, [:status, :error, :sent_at, :updated_at]},
      conflict_target: :dedupe_key
    )

    case result do
      :ok -> {:ok, :sent}
      {:error, _} = error -> error
    end
  end

  defp adapter do
    Application.get_env(:dairnexa, :sms_adapter, Dairnexa.Notifications.NullAdapter)
  end
end

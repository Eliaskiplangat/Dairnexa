defmodule Dairnexa.Auth do
  @moduledoc """
  Passwordless login: a farmer asks for a code by SMS, then exchanges the
  code for a long-lived session token.

  Safeguards: codes expire after 10 minutes, are stored hashed, allow 5 wrong
  guesses, are single use, and a phone can request at most 3 codes per 10
  minutes. Session tokens are random, stored hashed, and last 90 days.
  """

  import Ecto.Query
  alias Dairnexa.{Accounts, Notifications, Repo}
  alias Dairnexa.Accounts.{OtpCode, SessionToken, User}

  @otp_ttl_seconds 600
  @max_attempts 5
  @max_requests 3
  # Generous on purpose: carrier-grade NAT means many real farmers share one IP.
  @max_requests_per_ip 30
  @ip_window_seconds 3600
  @session_ttl_seconds 90 * 24 * 60 * 60
  @phone_format ~r/^\+254[17]\d{8}$/

  # --- One-time codes ---

  def request_otp(phone, ip \\ nil)

  def request_otp(phone, ip) when is_binary(phone) do
    phone = User.normalize_phone_number(phone)

    cond do
      not Regex.match?(@phone_format, phone) ->
        {:error, :invalid_phone}

      recent_request_count(phone) >= @max_requests ->
        {:error, :rate_limited}

      ip_limited?(ip) ->
        {:error, :rate_limited}

      true ->
        code = generate_code()

        {:ok, _} =
          Repo.insert(%OtpCode{
            phone: phone,
            code_hash: hash_code(phone, code),
            requested_ip: ip,
            expires_at: DateTime.add(DateTime.utc_now(), @otp_ttl_seconds)
          })

        message = "Your Dairnexa code is #{code}. It expires in 10 minutes. Do not share it."

        case Notifications.send_sms(phone, message) do
          :ok -> {:ok, phone}
          {:error, _reason} -> {:error, :sms_failed}
        end
    end
  end

  def request_otp(_, _), do: {:error, :invalid_phone}

  @doc """
  Checks a code. On success returns `{:ok, %{user: user, token: raw_token, new_user: boolean}}`,
  creating the user on first login. Wrong, expired and already-used codes all
  return the same `:invalid_code` so callers cannot tell them apart.
  """
  def verify_otp(phone, code, device \\ nil)

  def verify_otp(phone, code, device) when is_binary(phone) and is_binary(code) do
    phone = User.normalize_phone_number(phone)

    case latest_active_otp(phone) do
      nil ->
        {:error, :invalid_code}

      %OtpCode{attempts: attempts} when attempts >= @max_attempts ->
        {:error, :too_many_attempts}

      otp ->
        if Plug.Crypto.secure_compare(otp.code_hash, hash_code(phone, String.trim(code))) do
          consume_and_log_in(otp, phone, device)
        else
          Repo.update_all(from(o in OtpCode, where: o.id == ^otp.id), inc: [attempts: 1])
          {:error, :invalid_code}
        end
    end
  end

  def verify_otp(_phone, _code, _device), do: {:error, :invalid_code}

  defp consume_and_log_in(otp, phone, device) do
    # The is_nil check makes this a single-use gate even under concurrent requests.
    {count, _} =
      from(o in OtpCode, where: o.id == ^otp.id and is_nil(o.consumed_at))
      |> Repo.update_all(set: [consumed_at: DateTime.utc_now()])

    if count == 1 do
      {user, new_user?} = get_or_create_user(phone)
      {token, _record} = create_session_token(user, device)
      {:ok, %{user: user, token: token, new_user: new_user?}}
    else
      {:error, :invalid_code}
    end
  end

  defp get_or_create_user(phone) do
    case Accounts.get_user_by_phone(phone) do
      nil ->
        case Accounts.register_user(%{phone: phone}) do
          {:ok, user} -> {user, true}
          {:error, _} -> {Accounts.get_user_by_phone(phone), false}
        end

      user ->
        {user, false}
    end
  end

  defp latest_active_otp(phone) do
    now = DateTime.utc_now()

    from(o in OtpCode,
      where: o.phone == ^phone and is_nil(o.consumed_at) and o.expires_at > ^now,
      order_by: [desc: o.inserted_at],
      limit: 1
    )
    |> Repo.one()
  end

  # One IP asking for codes for many different numbers is SMS pumping.
  defp ip_limited?(nil), do: false

  defp ip_limited?(ip) do
    since = DateTime.add(DateTime.utc_now(), -@ip_window_seconds)

    count =
      from(o in OtpCode,
        where: o.requested_ip == ^ip and o.inserted_at > ^since,
        select: count(o.id)
      )
      |> Repo.one()

    count >= @max_requests_per_ip
  end

  defp recent_request_count(phone) do
    since = DateTime.add(DateTime.utc_now(), -@otp_ttl_seconds)

    from(o in OtpCode,
      where: o.phone == ^phone and o.inserted_at > ^since,
      select: count(o.id)
    )
    |> Repo.one()
  end

  defp generate_code do
    :crypto.strong_rand_bytes(4)
    |> :binary.decode_unsigned()
    |> rem(1_000_000)
    |> Integer.to_string()
    |> String.pad_leading(6, "0")
  end

  defp hash_code(phone, code) do
    :crypto.hash(:sha256, phone <> ":" <> code) |> Base.encode16(case: :lower)
  end

  # --- Session tokens ---

  @doc "Returns `{raw_token, record}`. The raw token is shown once and never stored."
  def create_session_token(%User{} = user, device \\ nil) do
    raw = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

    {:ok, record} =
      Repo.insert(%SessionToken{
        user_id: user.id,
        token_hash: hash_token(raw),
        device: device,
        expires_at: DateTime.add(DateTime.utc_now(), @session_ttl_seconds)
      })

    {raw, record}
  end

  def get_user_by_session_token(raw) when is_binary(raw) do
    hash = hash_token(raw)
    now = DateTime.utc_now()

    from(u in User,
      join: t in SessionToken,
      on: t.user_id == u.id,
      where: t.token_hash == ^hash and t.expires_at > ^now,
      select: u
    )
    |> Repo.one()
  end

  def get_user_by_session_token(_), do: nil

  def delete_session_token(raw) when is_binary(raw) do
    hash = hash_token(raw)
    Repo.delete_all(from(t in SessionToken, where: t.token_hash == ^hash))
    :ok
  end

  def delete_all_sessions(%User{id: user_id}) do
    Repo.delete_all(from(t in SessionToken, where: t.user_id == ^user_id))
    :ok
  end

  defp hash_token(raw), do: :crypto.hash(:sha256, raw)
end

defmodule Dairnexa.OtpIpLimitTest do
  use Dairnexa.DataCase, async: true

  alias Dairnexa.Auth

  # 0700000001, 0700000002, ... all valid Kenyan numbers. Not ...0000, which the
  # worker tests use for a simulated SMS failure.
  defp phone(i), do: "07" <> String.pad_leading(Integer.to_string(i), 8, "0")

  test "one IP can request only so many codes per hour" do
    for i <- 1..30, do: assert({:ok, _} = Auth.request_otp(phone(i), "203.0.113.7"))

    assert {:error, :rate_limited} = Auth.request_otp(phone(31), "203.0.113.7")
  end

  test "another IP is not affected" do
    for i <- 1..30, do: assert({:ok, _} = Auth.request_otp(phone(i), "203.0.113.7"))

    assert {:ok, _} = Auth.request_otp(phone(31), "203.0.113.8")
  end

  test "requests with no IP are not IP-limited" do
    for i <- 1..31, do: assert({:ok, _} = Auth.request_otp(phone(i)))
  end

  test "a rate-limited request sends no SMS" do
    for i <- 1..30, do: Auth.request_otp(phone(i), "203.0.113.7")
    for _ <- 1..30, do: assert_received({:sms_sent, _, _})

    assert {:error, :rate_limited} = Auth.request_otp(phone(31), "203.0.113.7")
    refute_received {:sms_sent, _, _}
  end
end

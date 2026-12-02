defmodule Dairnexa.AuthTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.Auth
  alias Dairnexa.Accounts.{OtpCode, SessionToken}

  defp request_code(phone) do
    assert {:ok, _} = Auth.request_otp(phone)
    assert_received {:sms_sent, _to, body}
    [code] = Regex.run(~r/\d{6}/, body)
    code
  end

  describe "request_otp/1" do
    test "texts a 6-digit code to the normalized number" do
      assert {:ok, "+254712345678"} = Auth.request_otp("0712 345 678")
      assert_received {:sms_sent, "+254712345678", body}
      assert body =~ ~r/\d{6}/
    end

    test "stores only a hash of the code" do
      code = request_code("0712345678")
      otp = Repo.one(OtpCode)
      refute otp.code_hash == code
    end

    test "rejects invalid phone numbers and sends nothing" do
      assert {:error, :invalid_phone} = Auth.request_otp("12345")
      assert {:error, :invalid_phone} = Auth.request_otp(nil)
      refute_received {:sms_sent, _, _}
    end

    test "limits requests per phone" do
      for _ <- 1..3, do: assert({:ok, _} = Auth.request_otp("0712345678"))
      assert {:error, :rate_limited} = Auth.request_otp("0712345678")
      assert {:ok, _} = Auth.request_otp("0722345678")
    end
  end

  describe "verify_otp/3" do
    test "creates the user on first login and returns a session token" do
      code = request_code("0712345678")

      assert {:ok, %{user: user, token: token, new_user: true}} =
               Auth.verify_otp("0712345678", code)

      assert user.phone == "+254712345678"
      assert Auth.get_user_by_session_token(token).id == user.id
    end

    test "an existing user is not new" do
      user = user_fixture(%{phone: "0712345678"})
      code = request_code("0712345678")

      assert {:ok, %{user: found, new_user: false}} = Auth.verify_otp("0712345678", code)
      assert found.id == user.id
    end

    test "a code works only once" do
      code = request_code("0712345678")
      assert {:ok, _} = Auth.verify_otp("0712345678", code)
      assert {:error, :invalid_code} = Auth.verify_otp("0712345678", code)
    end

    test "a wrong code is rejected" do
      code = request_code("0712345678")
      wrong = if code == "000000", do: "000001", else: "000000"
      assert {:error, :invalid_code} = Auth.verify_otp("0712345678", wrong)
    end

    test "locks out after 5 wrong guesses, even with the right code" do
      code = request_code("0712345678")
      wrong = if code == "000000", do: "000001", else: "000000"

      for _ <- 1..5, do: assert({:error, :invalid_code} = Auth.verify_otp("0712345678", wrong))
      assert {:error, :too_many_attempts} = Auth.verify_otp("0712345678", code)
    end

    test "an expired code is rejected" do
      code = request_code("0712345678")
      Repo.update_all(OtpCode, set: [expires_at: DateTime.add(DateTime.utc_now(), -10)])
      assert {:error, :invalid_code} = Auth.verify_otp("0712345678", code)
    end

    test "a code for a different phone is rejected" do
      code = request_code("0712345678")
      assert {:error, :invalid_code} = Auth.verify_otp("0722345678", code)
    end

    test "non-string input is rejected" do
      assert {:error, :invalid_code} = Auth.verify_otp("0712345678", 123_456)
      assert {:error, :invalid_code} = Auth.verify_otp(nil, "123456")
    end
  end

  describe "session tokens" do
    test "a token identifies its user" do
      user = user_fixture()
      {token, _} = Auth.create_session_token(user)
      assert Auth.get_user_by_session_token(token).id == user.id
    end

    test "only a hash is stored" do
      user = user_fixture()
      {token, record} = Auth.create_session_token(user)
      refute record.token_hash == token
    end

    test "unknown or malformed tokens find nobody" do
      assert Auth.get_user_by_session_token("nope") == nil
      assert Auth.get_user_by_session_token(nil) == nil
    end

    test "expired tokens find nobody" do
      user = user_fixture()
      {token, _} = Auth.create_session_token(user)
      Repo.update_all(SessionToken, set: [expires_at: DateTime.add(DateTime.utc_now(), -10)])
      assert Auth.get_user_by_session_token(token) == nil
    end

    test "delete_session_token logs out only that session" do
      user = user_fixture()
      {token1, _} = Auth.create_session_token(user)
      {token2, _} = Auth.create_session_token(user)

      assert :ok = Auth.delete_session_token(token1)
      assert Auth.get_user_by_session_token(token1) == nil
      assert Auth.get_user_by_session_token(token2)
    end

    test "delete_all_sessions logs out everywhere" do
      user = user_fixture()
      {token1, _} = Auth.create_session_token(user)
      {token2, _} = Auth.create_session_token(user)

      assert :ok = Auth.delete_all_sessions(user)
      assert Auth.get_user_by_session_token(token1) == nil
      assert Auth.get_user_by_session_token(token2) == nil
    end
  end
end

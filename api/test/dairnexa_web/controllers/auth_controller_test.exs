defmodule DairnexaWeb.AuthControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers

  setup %{conn: conn} do
    {:ok, conn: put_req_header(conn, "accept", "application/json")}
  end

  defp request_code(conn, phone) do
    conn = post(conn, "/api/auth/otp", %{phone: phone})
    assert json_response(conn, 202) == %{"status" => "code_sent"}
    assert_received {:sms_sent, _to, body}
    [code] = Regex.run(~r/\d{6}/, body)
    code
  end

  describe "POST /api/auth/otp" do
    test "sends a code", %{conn: conn} do
      conn = post(conn, "/api/auth/otp", %{phone: "0712345678"})
      assert json_response(conn, 202)
      assert_received {:sms_sent, "+254712345678", _body}
    end

    test "rejects an invalid phone", %{conn: conn} do
      conn = post(conn, "/api/auth/otp", %{phone: "12345"})
      assert %{"error" => "invalid_phone"} = json_response(conn, 422)
    end

    test "rejects a missing phone", %{conn: conn} do
      conn = post(conn, "/api/auth/otp", %{})
      assert %{"error" => "invalid_phone"} = json_response(conn, 422)
    end

    test "rate limits repeated requests", %{conn: conn} do
      for _ <- 1..3,
          do: assert(json_response(post(conn, "/api/auth/otp", %{phone: "0712345678"}), 202))

      conn = post(conn, "/api/auth/otp", %{phone: "0712345678"})
      assert %{"error" => "rate_limited"} = json_response(conn, 429)
    end
  end

  describe "POST /api/auth/verify" do
    test "logs in and returns a token that works on /api/me", %{conn: conn} do
      code = request_code(conn, "0712345678")

      resp =
        conn
        |> post("/api/auth/verify", %{phone: "0712345678", code: code})
        |> json_response(200)

      assert %{"token" => token, "new_user" => true, "user" => %{"phone" => "+254712345678"}} =
               resp

      me =
        conn
        |> put_req_header("authorization", "Bearer " <> token)
        |> get("/api/me")
        |> json_response(200)

      assert me["user"]["phone"] == "+254712345678"
      assert me["farms"] == []
    end

    test "a second login is not a new user", %{conn: conn} do
      user_fixture(%{phone: "0712345678"})
      code = request_code(conn, "0712345678")

      resp =
        conn |> post("/api/auth/verify", %{phone: "0712345678", code: code}) |> json_response(200)

      assert resp["new_user"] == false
    end

    test "rejects a wrong code", %{conn: conn} do
      code = request_code(conn, "0712345678")
      wrong = if code == "000000", do: "000001", else: "000000"

      conn = post(conn, "/api/auth/verify", %{phone: "0712345678", code: wrong})
      assert %{"error" => "invalid_code"} = json_response(conn, 401)
    end

    test "rejects a reused code", %{conn: conn} do
      code = request_code(conn, "0712345678")

      assert conn
             |> post("/api/auth/verify", %{phone: "0712345678", code: code})
             |> json_response(200)

      conn = post(conn, "/api/auth/verify", %{phone: "0712345678", code: code})
      assert %{"error" => "invalid_code"} = json_response(conn, 401)
    end

    test "locks out after five wrong codes", %{conn: conn} do
      code = request_code(conn, "0712345678")
      wrong = if code == "000000", do: "000001", else: "000000"

      for _ <- 1..5 do
        assert conn
               |> post("/api/auth/verify", %{phone: "0712345678", code: wrong})
               |> json_response(401)
      end

      conn = post(conn, "/api/auth/verify", %{phone: "0712345678", code: code})
      assert %{"error" => "too_many_attempts"} = json_response(conn, 429)
    end

    test "rejects missing params", %{conn: conn} do
      conn = post(conn, "/api/auth/verify", %{phone: "0712345678"})
      assert %{"error" => "invalid_code"} = json_response(conn, 401)
    end
  end

  describe "authenticated routes" do
    test "401 without a token", %{conn: conn} do
      assert %{"error" => "unauthorized"} = conn |> get("/api/me") |> json_response(401)
    end

    test "401 with a garbage token", %{conn: conn} do
      conn = conn |> put_req_header("authorization", "Bearer garbage") |> get("/api/me")
      assert json_response(conn, 401)
    end

    test "logout invalidates the token", %{conn: conn} do
      authed = log_in(conn, user_fixture())

      assert authed |> get("/api/me") |> json_response(200)
      assert authed |> delete("/api/auth/session") |> response(204)
      assert authed |> get("/api/me") |> json_response(401)
    end

    test "PATCH /api/me updates name but never the phone or language", %{conn: conn} do
      user = user_fixture(%{phone: "0712345678", language: :en})

      resp =
        conn
        |> log_in(user)
        |> patch("/api/me", %{name: "Chepkoech", phone: "0799999999"})
        |> json_response(200)

      assert resp["user"]["name"] == "Chepkoech"
      assert resp["user"]["language"] == "en"
      assert resp["user"]["phone"] == "+254712345678"
    end

    test "PATCH /api/me ignores phone because it cannot be changed", %{conn: conn} do
      user = user_fixture(%{phone: "0712345678"})

      resp =
        conn
        |> log_in(user)
        |> patch("/api/me", %{phone: "0799999999"})
        |> json_response(200)

      assert resp["user"]["phone"] == "+254712345678"
    end
  end
end

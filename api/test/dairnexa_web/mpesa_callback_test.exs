defmodule DairnexaWeb.MpesaCallbackTest do
  use Dairnexa.DataCase, async: true

  import Phoenix.ConnTest
  @endpoint DairnexaWeb.Endpoint

  @body %{"Body" => %{"stkCallback" => %{"CheckoutRequestID" => "unknown"}}}

  test "a wrong secret gets 404" do
    conn = post(build_conn(), "/api/mpesa/callback/wrong", @body)
    assert json_response(conn, 404)
  end

  test "the right secret is acknowledged, even for an unknown transaction" do
    conn = post(build_conn(), "/api/mpesa/callback/test-secret", @body)
    assert %{"ResultCode" => 0} = json_response(conn, 200)
  end
end

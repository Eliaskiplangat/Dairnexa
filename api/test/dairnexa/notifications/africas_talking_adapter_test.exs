defmodule Dairnexa.Notifications.AfricasTalkingAdapterTest do
  use ExUnit.Case, async: true

  alias Dairnexa.Notifications.AfricasTalkingAdapter, as: AT

  @config [
    username: "sandbox",
    api_key: "secret-key",
    sender_id: nil,
    base_url: "https://api.sandbox.africastalking.com",
    req_options: [plug: {Req.Test, AT}, retry: false]
  ]

  defp respond(recipients, message \\ "Sent") do
    fn conn ->
      Req.Test.json(conn, %{
        "SMSMessageData" => %{"Message" => message, "Recipients" => recipients}
      })
    end
  end

  test "sends the message with the right credentials and form" do
    parent = self()

    Req.Test.stub(AT, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)

      send(
        parent,
        {:request, conn.request_path, Plug.Conn.get_req_header(conn, "apikey"),
         URI.decode_query(body)}
      )

      Req.Test.json(conn, %{
        "SMSMessageData" => %{
          "Message" => "Sent to 1/1",
          "Recipients" => [
            %{"statusCode" => 101, "number" => "+254712345678", "status" => "Success"}
          ]
        }
      })
    end)

    assert :ok = AT.send_sms("+254712345678", "Hello", @config)

    assert_received {:request, "/version1/messaging", ["secret-key"], params}
    assert params == %{"username" => "sandbox", "to" => "+254712345678", "message" => "Hello"}
  end

  test "includes the sender id when configured" do
    parent = self()

    Req.Test.stub(AT, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:params, URI.decode_query(body)})
      respond([%{"statusCode" => 101, "status" => "Success"}]).(conn)
    end)

    assert :ok = AT.send_sms("+254712345678", "Hi", Keyword.put(@config, :sender_id, "DAIRNEXA"))
    assert_received {:params, %{"from" => "DAIRNEXA"}}
  end

  test "processed and queued statuses count as success" do
    for code <- [100, 102] do
      Req.Test.stub(AT, respond([%{"statusCode" => code, "status" => "Queued"}]))
      assert :ok = AT.send_sms("+254712345678", "Hi", @config)
    end
  end

  test "a rejected recipient is an error" do
    Req.Test.stub(AT, respond([%{"statusCode" => 403, "status" => "InvalidPhoneNumber"}]))

    assert {:error, {:rejected, "InvalidPhoneNumber"}} =
             AT.send_sms("+254712345678", "Hi", @config)
  end

  test "no recipients is an error carrying the provider's message" do
    Req.Test.stub(AT, respond([], "InvalidPhoneNumber"))

    assert {:error, {:rejected, "InvalidPhoneNumber"}} =
             AT.send_sms("+254712345678", "Hi", @config)
  end

  test "a bad API key (HTTP 401) is an error" do
    Req.Test.stub(AT, fn conn ->
      Plug.Conn.send_resp(conn, 401, "The supplied authentication is invalid")
    end)

    assert {:error, {:http, 401}} = AT.send_sms("+254712345678", "Hi", @config)
  end

  test "a network failure is an error" do
    Req.Test.stub(AT, fn conn -> Req.Test.transport_error(conn, :timeout) end)
    assert {:error, {:transport, _}} = AT.send_sms("+254712345678", "Hi", @config)
  end

  test "an unexpected response body is an error" do
    Req.Test.stub(AT, fn conn -> Req.Test.json(conn, %{"hello" => "world"}) end)
    assert {:error, :unexpected_response} = AT.send_sms("+254712345678", "Hi", @config)
  end

  test "missing credentials are reported, and nothing is sent" do
    assert {:error, :not_configured} = AT.send_sms("+254712345678", "Hi", [])

    assert {:error, :not_configured} =
             AT.send_sms("+254712345678", "Hi", Keyword.delete(@config, :api_key))
  end
end

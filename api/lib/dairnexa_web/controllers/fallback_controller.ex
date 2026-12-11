defmodule DairnexaWeb.FallbackController do
  @moduledoc """
  Turns `{:error, ...}` results from controller `with` blocks into responses,
  so controllers only write the happy path.
  """
  use DairnexaWeb, :controller
  require Logger
  alias DairnexaWeb.Errors

  def call(conn, {:error, :not_found}) do
    conn |> put_status(:not_found) |> json(%{error: "not_found"})
  end

  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: Errors.changeset_errors(changeset)})
  end

  def call(conn, {:error, {:invalid, field, message}}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: %{field => [message]}})
  end

  def call(conn, {:error, :invalid_amount}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: %{"amount_cents" => ["must be greater than zero"]}})
  end

  # --- Payments ---

  def call(conn, {:error, :payment_in_progress}) do
    conn
    |> put_status(:conflict)
    |> json(%{
      error: "payment_in_progress",
      message: "A payment prompt is already pending for this sale."
    })
  end

  def call(conn, {:error, reason}) when reason in [:overpayment, :invalid_phone] do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{error: to_string(reason), message: "Check the amount and phone number."})
  end

  def call(conn, {:error, :mpesa_not_configured}) do
    conn
    |> put_status(:service_unavailable)
    |> json(%{error: "mpesa_unavailable", message: "M-Pesa is not enabled."})
  end

  def call(conn, {:error, {kind, _detail}} = error)
      when kind in [:daraja, :daraja_network, :mpesa_oauth_failed],
      do: provider_error(conn, error)

  def call(conn, {:error, {:daraja_http, _status, _body}} = error),
    do: provider_error(conn, error)

  # Provider details go to the log, never to the client.
  defp provider_error(conn, {:error, reason}) do
    Logger.warning("payment provider error: #{inspect(reason)}")

    conn
    |> put_status(:bad_gateway)
    |> json(%{error: "payment_provider_error", message: "Could not reach M-Pesa. Try again."})
  end
end

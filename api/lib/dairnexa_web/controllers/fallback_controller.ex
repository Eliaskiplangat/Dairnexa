defmodule DairnexaWeb.FallbackController do
  @moduledoc """
  Turns `{:error, ...}` results from controller `with` blocks into responses,
  so controllers only write the happy path.
  """
  use DairnexaWeb, :controller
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

  def call(conn, {:error, :invalid_phone}) do
    conn |> put_status(:unprocessable_entity) |> json(%{errors: %{"phone" => ["must be a Kenyan mobile number"]}})
  end

  def call(conn, {:error, :overpayment}) do
    conn |> put_status(:unprocessable_entity) |> json(%{errors: %{"amount_cents" => ["cannot exceed the amount still owed"]}})
  end

  def call(conn, {:error, :mpesa_not_configured}) do
    conn |> put_status(:service_unavailable) |> json(%{error: "mpesa_not_configured"})
  end

  def call(conn, {:error, {:daraja, message}}) do
    conn |> put_status(:bad_gateway) |> json(%{error: "mpesa_error", message: message})
  end

  def call(conn, {:error, {:daraja_http, _status, body}}) do
    conn |> put_status(:bad_gateway) |> json(%{error: "mpesa_error", message: inspect(body)})
  end

  def call(conn, {:error, {:daraja_network, reason}}) do
    conn |> put_status(:bad_gateway) |> json(%{error: "mpesa_error", message: inspect(reason)})
  end

  def call(conn, {:error, {:mpesa_oauth_failed, reason}}) do
    conn |> put_status(:bad_gateway) |> json(%{error: "mpesa_error", message: inspect(reason)})
  end
end

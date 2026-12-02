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
end

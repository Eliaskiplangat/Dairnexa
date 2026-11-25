defmodule Cheboin.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "users" do
    field :phone, :string
    field :name, :string
    field :language, Ecto.Enum, values: [:en, :sw], default: :en

    has_many :memberships, Cheboin.Accounts.Membership

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(user, attrs) do
    user
    |> cast(attrs, [:phone, :name, :language])
    |> validate_required([:phone])
    |> update_change(:phone, &normalize_phone_number/1)
    |> validate_format(:phone, ~r/^\+254[17]\d{8}$/,
      message: "must be a valid Kenyan phone number"
    )
    |> unique_constraint(:phone)
  end

  @doc "Normalizes 0712345678, 254712345678 and +254712345678 to +254712345678."
  def normalize_phone_number(phone) do
    digits = String.replace(phone, ~r/[\s\-\(\)]/, "")

    cond do
      String.starts_with?(digits, "+254") -> digits
      String.starts_with?(digits, "254") -> "+" <> digits
      String.starts_with?(digits, "0") -> "+254" <> String.slice(digits, 1..-1//1)
      true -> digits
    end
  end
end

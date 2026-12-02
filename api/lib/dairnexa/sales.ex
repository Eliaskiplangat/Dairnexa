defmodule Dairnexa.Sales do
  import Ecto.Query
  alias Dairnexa.Repo
  alias Dairnexa.Sales.{Buyer, MilkSale}

  # --- Buyers ---

  def create_buyer(farm_id, attrs) do
    %Buyer{farm_id: farm_id} |> Buyer.changeset(attrs) |> Repo.insert()
  end

  def list_buyers(farm_id) do
    from(b in Buyer, where: b.farm_id == ^farm_id and is_nil(b.deleted_at), order_by: b.name)
    |> Repo.all()
  end

  def buyer_in_farm?(farm_id, buyer_id) do
    from(b in Buyer, where: b.id == ^buyer_id and b.farm_id == ^farm_id and is_nil(b.deleted_at))
    |> Repo.exists?()
  end

  # --- Sales ---

  @doc "Records a milk sale. Idempotent on `id`, so offline retries are safe."
  def record_sale(farm_id, attrs) do
    %MilkSale{farm_id: farm_id}
    |> MilkSale.changeset(attrs)
    |> check_buyer_in_farm(farm_id)
    |> Repo.insert(on_conflict: :nothing, conflict_target: :id)
  end

  def get_sale(farm_id, id) do
    from(s in MilkSale, where: s.farm_id == ^farm_id and s.id == ^id and is_nil(s.deleted_at))
    |> Repo.one()
  end

  @doc "Soft delete: history is kept and the deletion can sync."
  def delete_sale(%MilkSale{} = sale) do
    sale
    |> Ecto.Changeset.change(deleted_at: DateTime.utc_now())
    |> Repo.update()
  end

  def list_sales(farm_id, start_date, end_date) do
    from(s in MilkSale,
      where:
        s.farm_id == ^farm_id and is_nil(s.deleted_at) and s.sold_on >= ^start_date and
          s.sold_on <= ^end_date,
      order_by: [desc: s.sold_on, desc: s.inserted_at]
    )
    |> Repo.all()
  end

  @doc "Adds a payment (in cents) to a sale. Cannot exceed the sale amount."
  def record_payment(%MilkSale{} = sale, cents) when is_integer(cents) and cents > 0 do
    sale
    |> MilkSale.payment_changeset(%{paid_cents: sale.paid_cents + cents})
    |> Repo.update()
  end

  def record_payment(_sale, _cents), do: {:error, :invalid_amount}

  defdelegate status(sale), to: MilkSale

  # --- Totals (all money in integer cents) ---

  def total_income(farm_id, start_date, end_date) do
    from(s in MilkSale,
      where:
        s.farm_id == ^farm_id and is_nil(s.deleted_at) and s.sold_on >= ^start_date and
          s.sold_on <= ^end_date,
      select: type(coalesce(sum(s.amount_cents), 0), :integer)
    )
    |> Repo.one()
  end

  def total_litres_sold(farm_id, start_date, end_date) do
    total =
      from(s in MilkSale,
        where:
          s.farm_id == ^farm_id and is_nil(s.deleted_at) and s.sold_on >= ^start_date and
            s.sold_on <= ^end_date,
        select: sum(s.litres)
      )
      |> Repo.one()

    total || Decimal.new(0)
  end

  @doc "Money buyers still owe the farm, across all time."
  def outstanding_cents(farm_id) do
    from(s in MilkSale,
      where: s.farm_id == ^farm_id and is_nil(s.deleted_at),
      select: type(coalesce(sum(s.amount_cents - s.paid_cents), 0), :integer)
    )
    |> Repo.one()
  end

  defp check_buyer_in_farm(%{valid?: true} = changeset, farm_id) do
    case Ecto.Changeset.get_field(changeset, :buyer_id) do
      nil ->
        changeset

      buyer_id ->
        if buyer_in_farm?(farm_id, buyer_id) do
          changeset
        else
          Ecto.Changeset.add_error(changeset, :buyer_id, "does not belong to this farm")
        end
    end
  end

  defp check_buyer_in_farm(changeset, _farm_id), do: changeset
end

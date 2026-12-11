defmodule Dairnexa.Sales do
  import Ecto.Query
  alias Dairnexa.{Clock, Repo}
  alias Dairnexa.Sales.{Buyer, MilkSale, SalePayment}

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

  # --- Payments (a ledger; milk_sales.paid_cents is its cached total) ---

  @doc """
  Records a payment (in cents) for a sale: one ledger row, and the sale's
  `paid_cents` goes up by the same amount. The sale row is locked, so
  concurrent payments cannot overwrite each other, and a payment that would
  exceed the sale amount is refused with nothing written.

  Options: `:source` (:manual by default, or :mpesa), `:receipt` (unique),
  `:paid_on`, `:id` (a client-supplied UUID).

  Returns `{:ok, sale}` or `{:error, changeset | :not_found | :invalid_amount}`.
  """
  def record_payment(sale, cents, opts \\ [])

  def record_payment(%MilkSale{} = sale, cents, opts) when is_integer(cents) and cents > 0 do
    in_transaction(fn ->
      with {:ok, locked} <- lock_sale(sale.id) do
        add_payment(locked, cents, opts)
      end
    end)
  end

  def record_payment(_sale, _cents, _opts), do: {:error, :invalid_amount}

  @doc """
  For phones that still send a running total (`paid_cents`). The total can
  only go up: an increase is recorded as a :legacy_sync payment for the
  difference, and a lower or equal value is ignored, so a stale phone can
  never erase a payment (for example an M-Pesa one) it has not seen yet.
  """
  def raise_paid_to(%MilkSale{} = sale, target) when is_integer(target) do
    in_transaction(fn ->
      with {:ok, locked} <- lock_sale(sale.id) do
        difference = target - locked.paid_cents

        cond do
          target < 0 -> {:error, MilkSale.payment_changeset(locked, %{paid_cents: target})}
          difference > 0 -> add_payment(locked, difference, source: :legacy_sync)
          true -> {:ok, locked}
        end
      end
    end)
  end

  def list_payments(farm_id, sale_id) do
    from(p in SalePayment,
      where: p.farm_id == ^farm_id and p.sale_id == ^sale_id and is_nil(p.deleted_at),
      order_by: [p.inserted_at]
    )
    |> Repo.all()
  end

  defdelegate status(sale), to: MilkSale

  # Validates first, then writes the ledger row and the new total, so an
  # error return never leaves a half-applied payment behind (this matters
  # when the caller is already inside a larger transaction).
  defp add_payment(locked, cents, opts) do
    changeset = MilkSale.payment_changeset(locked, %{paid_cents: locked.paid_cents + cents})

    if changeset.valid? do
      with {:ok, _payment} <- insert_payment(locked, cents, opts) do
        Repo.update(changeset)
      end
    else
      {:error, changeset}
    end
  end

  defp insert_payment(sale, cents, opts) do
    %SalePayment{
      id: Keyword.get(opts, :id) || Ecto.UUID.generate(),
      farm_id: sale.farm_id,
      sale_id: sale.id,
      amount_cents: cents,
      paid_on: Keyword.get(opts, :paid_on) || Clock.today(),
      source: Keyword.get(opts, :source, :manual),
      receipt: Keyword.get(opts, :receipt)
    }
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.unique_constraint(:receipt)
    |> Ecto.Changeset.unique_constraint(:id, name: :sale_payments_pkey)
    |> Repo.insert()
  end

  defp lock_sale(sale_id) do
    case Repo.one(
           from(s in MilkSale,
             where: s.id == ^sale_id and is_nil(s.deleted_at),
             lock: "FOR UPDATE"
           )
         ) do
      nil -> {:error, :not_found}
      sale -> {:ok, sale}
    end
  end

  # Joins the caller's transaction if there is one. Otherwise opens its own,
  # so the row lock is held until the write is done.
  defp in_transaction(fun) do
    if Repo.in_transaction?() do
      fun.()
    else
      case Repo.transaction(fn ->
             case fun.() do
               {:ok, value} -> value
               {:error, reason} -> Repo.rollback(reason)
             end
           end) do
        {:ok, value} -> {:ok, value}
        {:error, reason} -> {:error, reason}
      end
    end
  end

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

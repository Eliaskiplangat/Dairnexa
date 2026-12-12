defmodule Dairnexa.Sync.Mutations do
  @moduledoc """
  Applies one change pushed from a phone, through the same contexts the REST
  API uses, so every validation and farm-isolation rule still applies.

  Returns `:ok` or `{:error, reason}` where reason is `:invalid`,
  `:unsupported`, `:forbidden`, or `{:validation, changeset}`. Errors are
  permanent: the phone should show them rather than retry.

  Rules:
    * Every operation is idempotent, so retrying a push is always safe.
    * A deleted record stays deleted: later edits to it are accepted and ignored.
    * Animals and milk records can be edited after creation. A sale can be created
      with a payment, and afterwards only its paid amount can change. Everything else is create-only.
    * `paid_cents` is synced as a value, not an increment, so a retried
      payment can never be counted twice.
  """

  alias Dairnexa.{Finance, Herd, Milk, Repo, Reproduction, Sales}
  alias Dairnexa.Accounts.Permissions

  @permissions %{
    {"animals", "upsert"} => :edit_herd,
    {"animals", "delete"} => :delete_animal,
    {"milk_records", "upsert"} => :record_milk,
    {"milk_records", "delete"} => :delete_milk,
    {"buyers", "upsert"} => :manage_money,
    {"milk_sales", "upsert"} => :manage_money,
    {"milk_sales", "delete"} => :manage_money,
    {"expenses", "upsert"} => :manage_money,
    {"expenses", "delete"} => :manage_money,
    {"sale_payments", "upsert"} => :manage_money,
    {"heat_events", "upsert"} => :record_reproduction,
    {"inseminations", "upsert"} => :record_reproduction,
    {"pregnancy_checks", "upsert"} => :record_reproduction,
    {"calvings", "upsert"} => :record_reproduction
  }

  def run(farm_id, role, %{"table" => table, "op" => op, "id" => id} = mutation)
      when is_binary(table) and is_binary(op) do
    with {:ok, permission} <- permission_for(table, op),
         :ok <- authorize(role, permission),
         {:ok, uuid} <- cast_id(id),
         {:ok, data} <- data_for(op, mutation) do
      handle(table, op, farm_id, uuid, data)
    end
  end

  def run(_farm_id, _role, _mutation), do: {:error, :invalid}

  # --- Animals ---

  defp handle("animals", "upsert", farm_id, id, data) do
    case Repo.get_by(Herd.Animal, id: id, farm_id: farm_id) do
      nil -> to_result(Herd.create_animal(farm_id, Map.put(data, "id", id)))
      %{deleted_at: deleted_at} when not is_nil(deleted_at) -> :ok
      animal -> to_result(Herd.update_animal(animal, Map.drop(data, ["id"])))
    end
  end

  defp handle("animals", "delete", farm_id, id, _data) do
    case Herd.get_animal(farm_id, id) do
      nil -> :ok
      animal -> to_result(Herd.delete_animal(animal))
    end
  end

  # --- Milk ---

  defp handle("milk_records", "upsert", farm_id, id, data) do
    case Repo.get_by(Milk.MilkRecord, id: id, farm_id: farm_id) do
      nil -> to_result(Milk.record_milk(farm_id, Map.put(data, "id", id)))
      %{deleted_at: deleted_at} when not is_nil(deleted_at) -> :ok
      record -> to_result(Milk.update_record(record, data))
    end
  end

  defp handle("milk_records", "delete", farm_id, id, _data) do
    case Milk.get_record(farm_id, id) do
      nil -> :ok
      record -> to_result(Milk.delete_record(record))
    end
  end

  # --- Money ---

  defp handle("buyers", "upsert", farm_id, id, data) do
    insert_only(Sales.Buyer, farm_id, id, fn ->
      Sales.create_buyer(farm_id, Map.put(data, "id", id))
    end)
  end

  defp handle("milk_sales", "upsert", farm_id, id, data) do
    case Repo.get_by(Sales.MilkSale, id: id, farm_id: farm_id) do
      nil -> create_sale(farm_id, id, data)
      %{deleted_at: deleted_at} when not is_nil(deleted_at) -> :ok
      sale -> update_paid(sale, data)
    end
  end

  defp handle("milk_sales", "delete", farm_id, id, _data) do
    case Sales.get_sale(farm_id, id) do
      nil -> :ok
      sale -> to_result(Sales.delete_sale(sale))
    end
  end

  defp handle("expenses", "upsert", farm_id, id, data) do
    insert_only(Finance.Expense, farm_id, id, fn ->
      Finance.record_expense(farm_id, Map.put(data, "id", id))
    end)
  end

  defp handle("expenses", "delete", farm_id, id, _data) do
    case Finance.get_expense(farm_id, id) do
      nil -> :ok
      expense -> to_result(Finance.delete_expense(expense))
    end
  end

  # --- Sale payments (create-only: a payment is never edited or deleted) ---

  defp handle("sale_payments", "upsert", farm_id, id, data) do
    insert_only(Sales.SalePayment, farm_id, id, fn -> create_payment(farm_id, id, data) end)
  end

  # --- Reproduction (create-only; recording an insemination schedules its reminders) ---

  defp handle("heat_events", "upsert", farm_id, id, data) do
    insert_only(Reproduction.HeatEvent, farm_id, id, fn ->
      Reproduction.record_heat(farm_id, Map.put(data, "id", id))
    end)
  end

  defp handle("inseminations", "upsert", farm_id, id, data) do
    insert_only(Reproduction.Insemination, farm_id, id, fn ->
      Reproduction.record_insemination(farm_id, Map.put(data, "id", id))
    end)
  end

  defp handle("pregnancy_checks", "upsert", farm_id, id, data) do
    insert_only(Reproduction.PregnancyCheck, farm_id, id, fn ->
      Reproduction.record_pregnancy_check(farm_id, Map.put(data, "id", id))
    end)
  end

  defp handle("calvings", "upsert", farm_id, id, data) do
    insert_only(Reproduction.Calving, farm_id, id, fn ->
      Reproduction.record_calving(farm_id, Map.put(data, "id", id))
    end)
  end

  # --- Helpers ---

  defp insert_only(schema, farm_id, id, insert_fun) do
    case Repo.get_by(schema, id: id, farm_id: farm_id) do
      nil -> to_result(insert_fun.())
      _existing -> :ok
    end
  end

  # A phone can record a sale and the payment for it before it ever syncs, and the two
  # edits then travel as one change. The sale and its payment are saved together or not
  # at all, so a payment can never be lost and a half-saved sale can never exist.
  defp create_sale(farm_id, id, data) do
    result =
      Repo.transaction(fn ->
        with {:ok, sale} <- Sales.record_sale(farm_id, Map.put(data, "id", id)),
             :ok <- update_paid(sale, data) do
          :ok
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)

    case result do
      {:ok, :ok} -> :ok
      {:error, %Ecto.Changeset{} = changeset} -> {:error, {:validation, changeset}}
      {:error, reason} -> {:error, reason}
    end
  end

  # A phone sends its running total. The server only ever raises the total
  # (recording the difference in the ledger), so a stale value cannot erase
  # a payment the phone has not seen, such as an M-Pesa one.
  defp update_paid(sale, %{"paid_cents" => paid}) when is_integer(paid) do
    sale
    |> Sales.raise_paid_to(paid)
    |> to_result()
  end

  defp update_paid(_sale, _data), do: :ok

  # The phone chooses the payment id (so retries are safe), but never whether a payment
  # counts as confirmed by Safaricom. A phone's payments are :manual, or :mpesa_reported
  # when the farmer typed the M-Pesa code from their confirmation SMS. :mpesa is reserved
  # for payments the server confirmed itself.
  defp create_payment(farm_id, id, data) do
    with sale_id when is_binary(sale_id) <- data["sale_id"],
         {:ok, uuid} <- Ecto.UUID.cast(sale_id),
         %Sales.MilkSale{} = sale <- Sales.get_sale(farm_id, uuid),
         cents when is_integer(cents) and cents > 0 <- data["amount_cents"],
         {:ok, receipt} <- clean_receipt(data["receipt"]) do
      source = if receipt, do: :mpesa_reported, else: :manual

      Sales.record_payment(
        sale,
        cents,
        [id: id, source: source, receipt: receipt] ++ paid_on_opts(data["paid_on"])
      )
    else
      {:error, %Ecto.Changeset{}} = error -> error
      _ -> {:error, :invalid}
    end
  end

  # An M-Pesa code is 8 to 12 letters and digits (normally 10). Blank means "no code".
  defp clean_receipt(nil), do: {:ok, nil}

  defp clean_receipt(value) when is_binary(value) do
    code = value |> String.trim() |> String.upcase()

    cond do
      code == "" -> {:ok, nil}
      Regex.match?(~r/^[A-Z0-9]{8,12}$/, code) -> {:ok, code}
      true -> {:error, bad_receipt()}
    end
  end

  defp clean_receipt(_value), do: {:error, bad_receipt()}

  defp bad_receipt do
    %Sales.SalePayment{}
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.add_error(:receipt, "is not a valid M-Pesa code")
  end

  defp paid_on_opts(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> [paid_on: date]
      _ -> []
    end
  end

  defp paid_on_opts(_value), do: []

  defp permission_for(table, op) do
    case Map.fetch(@permissions, {table, op}) do
      {:ok, permission} -> {:ok, permission}
      :error -> {:error, :unsupported}
    end
  end

  defp authorize(role, permission) do
    if Permissions.can?(role, permission), do: :ok, else: {:error, :forbidden}
  end

  defp cast_id(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :invalid}
    end
  end

  defp data_for("upsert", %{"data" => data}) when is_map(data), do: {:ok, data}
  defp data_for("upsert", _mutation), do: {:error, :invalid}
  defp data_for("delete", _mutation), do: {:ok, %{}}

  defp to_result({:ok, _}), do: :ok
  defp to_result({:error, %Ecto.Changeset{} = changeset}), do: {:error, {:validation, changeset}}
  defp to_result({:error, reason}) when is_atom(reason), do: {:error, reason}
end

defmodule Dairnexa.Payments do
  @moduledoc """
  M-Pesa STK Push for milk sales.

  Statuses: "pending", "success", "failed", and "needs_review" (money may have
  moved but we could not safely apply it: a human must look). Callbacks are
  processed under a row lock, so Safaricom retries and concurrent callbacks
  cannot double-apply a payment.
  """
  import Ecto.Query
  alias Dairnexa.Repo
  alias Dairnexa.Payments.MpesaTransaction
  alias Dairnexa.Sales
  alias Dairnexa.Sales.MilkSale

  # An STK prompt times out on the customer's phone well within this window.
  @pending_window_seconds 300

  def initiate(farm_id, sale_id, phone, amount_cents) do
    with {:ok, sale} <- fetch_sale(farm_id, sale_id),
         :ok <- validate_amount(sale, amount_cents),
         :ok <- ensure_none_pending(sale.id),
         {:ok, phone} <- normalize_phone(phone),
         {:ok, response} <-
           adapter().initiate(%{
             phone: phone,
             amount_cents: amount_cents,
             account_reference: String.slice(sale.id, 0, 12),
             transaction_desc: "Dairnexa sale payment"
           }) do
      %MpesaTransaction{}
      |> MpesaTransaction.changeset(%{
        farm_id: farm_id,
        sale_id: sale.id,
        phone: phone,
        amount_cents: amount_cents,
        merchant_request_id: response["MerchantRequestID"],
        checkout_request_id: response["CheckoutRequestID"],
        status: "pending"
      })
      |> Repo.insert()
    end
  end

  def get(farm_id, checkout_request_id) do
    from(t in MpesaTransaction,
      where: t.farm_id == ^farm_id and t.checkout_request_id == ^checkout_request_id
    )
    |> Repo.one()
  end

  @doc """
  Applies a Daraja STK callback. Returns `{:ok, transaction}`,
  `{:error, :not_found}` for an unknown checkout id, or
  `{:error, :invalid_callback}`. A transaction that is no longer pending is
  returned unchanged, which makes retries safe.
  """
  def callback(params) do
    body = get_in(params, ["Body", "stkCallback"]) || %{}

    case body["CheckoutRequestID"] do
      checkout_id when is_binary(checkout_id) ->
        Repo.transaction(fn ->
          transaction =
            from(t in MpesaTransaction,
              where: t.checkout_request_id == ^checkout_id,
              lock: "FOR UPDATE"
            )
            |> Repo.one()

          cond do
            is_nil(transaction) -> Repo.rollback(:not_found)
            transaction.status != "pending" -> transaction
            true -> reconcile(transaction, body)
          end
        end)

      _ ->
        {:error, :invalid_callback}
    end
  end

  # --- Reconciliation (always runs inside the callback transaction) ---

  defp reconcile(transaction, %{"ResultCode" => 0} = callback) do
    items = get_in(callback, ["CallbackMetadata", "Item"]) || []
    receipt = find_item(items, "MpesaReceiptNumber")
    paid_cents = callback_amount_cents(find_item(items, "Amount"), transaction.amount_cents)

    duplicate? = duplicate_receipt?(receipt, transaction.id)
    storable_receipt = if duplicate?, do: nil, else: receipt

    cond do
      duplicate? ->
        review(transaction, callback, "Receipt was already used by another transaction", nil)

      paid_cents != transaction.amount_cents ->
        review(
          transaction,
          callback,
          "Callback amount does not match the requested amount",
          storable_receipt
        )

      true ->
        apply_payment(transaction, callback, storable_receipt, paid_cents)
    end
  end

  defp reconcile(transaction, callback) do
    update!(transaction, %{
      status: "failed",
      result_code: callback["ResultCode"],
      result_desc: callback["ResultDesc"]
    })
  end

  defp apply_payment(%{sale_id: nil} = transaction, callback, receipt, _cents) do
    review(transaction, callback, "Sale no longer exists", receipt)
  end

  defp apply_payment(transaction, callback, receipt, cents) do
    # Lock the sale so concurrent payments cannot overwrite each other's paid_cents.
    sale =
      from(s in MilkSale,
        where: s.id == ^transaction.sale_id and is_nil(s.deleted_at),
        lock: "FOR UPDATE"
      )
      |> Repo.one()

    case sale && Sales.record_payment(sale, cents, source: :mpesa, receipt: receipt) do
      {:ok, _sale} ->
        update!(transaction, %{
          status: "success",
          result_code: 0,
          result_desc: callback["ResultDesc"],
          receipt: receipt
        })

      _ ->
        review(
          transaction,
          callback,
          "Payment received but could not be applied to the sale",
          receipt
        )
    end
  end

  defp review(transaction, callback, reason, receipt) do
    update!(transaction, %{
      status: "needs_review",
      result_code: callback["ResultCode"],
      result_desc: reason,
      receipt: receipt
    })
  end

  defp update!(transaction, attrs) do
    transaction |> Ecto.Changeset.change(attrs) |> Repo.update!()
  end

  defp duplicate_receipt?(receipt, transaction_id) when is_binary(receipt) do
    from(t in MpesaTransaction, where: t.receipt == ^receipt and t.id != ^transaction_id)
    |> Repo.exists?()
  end

  defp duplicate_receipt?(_receipt, _transaction_id), do: false

  defp callback_amount_cents(nil, requested_cents), do: requested_cents

  defp callback_amount_cents(amount, requested_cents) when is_number(amount) do
    cents = round(amount * 100)
    if cents > 0, do: cents, else: requested_cents
  end

  defp callback_amount_cents(_amount, requested_cents), do: requested_cents

  defp find_item(items, name) do
    Enum.find_value(items, fn item -> if item["Name"] == name, do: item["Value"] end)
  end

  # --- Validation ---

  defp fetch_sale(farm_id, sale_id) do
    with {:ok, sale_id} <- Ecto.UUID.cast(sale_id),
         %MilkSale{} = sale <- Sales.get_sale(farm_id, sale_id) do
      {:ok, sale}
    else
      _ -> {:error, :not_found}
    end
  end

  defp validate_amount(sale, amount_cents) do
    balance = max(sale.amount_cents - sale.paid_cents, 0)

    cond do
      amount_cents <= 0 -> {:error, :invalid_amount}
      amount_cents > balance -> {:error, :overpayment}
      rem(amount_cents, 100) != 0 -> {:error, :invalid_amount}
      true -> :ok
    end
  end

  # Two live prompts for one sale could both succeed and overpay it.
  defp ensure_none_pending(sale_id) do
    since = DateTime.add(DateTime.utc_now(), -@pending_window_seconds)

    pending? =
      from(t in MpesaTransaction,
        where: t.sale_id == ^sale_id and t.status == "pending" and t.inserted_at > ^since
      )
      |> Repo.exists?()

    if pending?, do: {:error, :payment_in_progress}, else: :ok
  end

  defp normalize_phone(phone) when is_binary(phone) do
    digits = String.replace(phone, ~r/[^0-9]/, "")

    cond do
      String.starts_with?(digits, "254") and String.length(digits) == 12 ->
        {:ok, digits}

      String.starts_with?(digits, "0") and String.length(digits) == 10 ->
        {:ok, "254" <> String.slice(digits, 1, 9)}

      true ->
        {:error, :invalid_phone}
    end
  end

  defp normalize_phone(_phone), do: {:error, :invalid_phone}

  defp adapter do
    Application.get_env(:dairnexa, :mpesa_adapter, Dairnexa.Payments.Safaricom)
  end
end

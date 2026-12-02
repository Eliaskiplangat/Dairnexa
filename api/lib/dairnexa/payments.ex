defmodule Dairnexa.Payments do
  import Ecto.Query
  alias Dairnexa.Repo
  alias Dairnexa.Payments.MpesaTransaction
  alias Dairnexa.Sales

  def initiate(farm_id, sale_id, phone, amount_cents) do
    with {:ok, sale} <- fetch_sale(farm_id, sale_id),
         :ok <- validate_amount(sale, amount_cents),
         {:ok, phone} <- normalize_phone(phone),
         {:ok, response} <- adapter().initiate(%{
           phone: phone,
           amount_cents: amount_cents,
           account_reference: String.slice(sale_id, 0, 12),
           transaction_desc: "Dairnexa sale payment"
         }) do
      %MpesaTransaction{}
      |> MpesaTransaction.changeset(%{
        farm_id: farm_id,
        sale_id: sale_id,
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
      where: t.farm_id == ^farm_id and t.checkout_request_id == ^checkout_request_id)
    |> Repo.one()
  end

  def callback(params) do
    body = get_in(params, ["Body", "stkCallback"] ) || %{}
    checkout_id = body["CheckoutRequestID"]

    if is_binary(checkout_id) do
      Repo.transaction(fn ->
        transaction = Repo.get_by(MpesaTransaction, checkout_request_id: checkout_id)

        if transaction && transaction.status == "pending" do
          reconcile(transaction, body)
        else
          transaction
        end
      end)
      |> then(fn
        {:ok, {:ok, result}} -> {:ok, result}
        {:ok, result} -> {:ok, result}
        {:error, reason} -> {:error, reason}
      end)
    else
      {:error, :invalid_callback}
    end
  end

  defp reconcile(transaction, callback) do
    result_code = callback["ResultCode"]

    if result_code == 0 do
      metadata = callback["CallbackMetadata"] || %{}
      items = metadata["Item"] || []
      receipt = find_item(items, "MpesaReceiptNumber")
      amount = find_item(items, "Amount")
      paid_cents = callback_amount_cents(amount, transaction.amount_cents)

      if paid_cents != transaction.amount_cents do
        transaction
        |> change_transaction(%{
          status: "failed",
          result_code: 1,
          result_desc: "Callback amount does not match the requested amount"
        })
      else
        existing_receipt = if is_binary(receipt), do: Repo.get_by(MpesaTransaction, receipt: receipt), else: nil

        updated =
          transaction
          |> change_transaction(%{
            status: "success",
            result_code: 0,
            result_desc: callback["ResultDesc"],
            receipt: receipt || transaction.receipt
          })

        case updated do
          {:ok, updated_transaction} ->
            if existing_receipt && existing_receipt.id != updated_transaction.id do
              {:ok, updated_transaction}
            else
              apply_successful_payment({:ok, updated_transaction}, paid_cents)
            end
          error -> error
        end
      end
    else
      transaction
      |> Ecto.Changeset.change(%{
        status: "failed",
        result_code: result_code,
        result_desc: callback["ResultDesc"]
      })
      |> then(fn changeset -> Repo.update(changeset) end)
    end
  end

  defp apply_successful_payment({:ok, transaction}, amount_cents) do
    sale = Repo.get(Sales.MilkSale, transaction.sale_id)

    if sale do
      case Sales.record_payment(sale, amount_cents) do
        {:ok, _sale} -> {:ok, Repo.get(MpesaTransaction, transaction.id)}
        {:error, _reason} -> {:ok, Repo.get(MpesaTransaction, transaction.id)}
      end
    else
      {:ok, Repo.get(MpesaTransaction, transaction.id)}
    end
  end

  defp apply_successful_payment(result, _amount_cents), do: result

  defp change_transaction(transaction, attrs) do
    transaction
    |> Ecto.Changeset.change(attrs)
    |> Repo.update()
  end

  defp callback_amount_cents(nil, requested_cents), do: requested_cents
  defp callback_amount_cents(amount, requested_cents) when is_number(amount) do
    callback_cents = round(amount * 100)
    if callback_cents > 0, do: callback_cents, else: requested_cents
  end
  defp callback_amount_cents(_amount, requested_cents), do: requested_cents

  defp find_item(items, name) do
    Enum.find_value(items, fn item ->
      if item["Name"] == name, do: item["Value"]
    end)
  end

  defp fetch_sale(farm_id, sale_id) do
    with {:ok, sale_id} <- Ecto.UUID.cast(sale_id),
         %Sales.MilkSale{} = sale <- Sales.get_sale(farm_id, sale_id) do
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

  defp normalize_phone(phone) when is_binary(phone) do
    digits = phone |> String.replace(~r/[^0-9]/, "")

    cond do
      String.starts_with?(digits, "254") and String.length(digits) == 12 -> {:ok, digits}
      String.starts_with?(digits, "0") and String.length(digits) == 10 -> {:ok, "254" <> String.slice(digits, 1, 9)}
      true -> {:error, :invalid_phone}
    end
  end

  defp normalize_phone(_phone), do: {:error, :invalid_phone}

  defp adapter do
    Application.get_env(:dairnexa, :mpesa_adapter, Dairnexa.Payments.Safaricom)
  end
end

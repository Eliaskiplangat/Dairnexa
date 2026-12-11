defmodule Dairnexa.Sync.Registry do
  @moduledoc """
  The tables that sync to phones, which permission is needed to see each, and
  which fields are sent. Reminders are pull-only: the server generates them.
  """

  @tables [
    %{
      name: "animals",
      schema: Dairnexa.Herd.Animal,
      view: :view_herd,
      fields: [
        :id,
        :tag,
        :name,
        :breed,
        :date_of_birth,
        :status,
        :dam_id,
        :deleted_at,
        :updated_at
      ]
    },
    %{
      name: "milk_records",
      schema: Dairnexa.Milk.MilkRecord,
      view: :view_milk,
      fields: [:id, :animal_id, :recorded_on, :session, :litres, :notes, :deleted_at, :updated_at]
    },
    %{
      name: "buyers",
      schema: Dairnexa.Sales.Buyer,
      view: :view_money,
      fields: [:id, :name, :kind, :phone, :deleted_at, :updated_at]
    },
    %{
      name: "milk_sales",
      schema: Dairnexa.Sales.MilkSale,
      view: :view_money,
      fields: [
        :id,
        :buyer_id,
        :sold_on,
        :litres,
        :price_cents,
        :amount_cents,
        :paid_cents,
        :notes,
        :deleted_at,
        :updated_at
      ]
    },
    %{
      name: "expenses",
      schema: Dairnexa.Finance.Expense,
      view: :view_money,
      fields: [
        :id,
        :category,
        :spent_on,
        :amount_cents,
        :description,
        :item,
        :quantity,
        :unit,
        :deleted_at,
        :updated_at
      ]
    },
    %{
      name: "heat_events",
      schema: Dairnexa.Reproduction.HeatEvent,
      view: :view_reproduction,
      fields: [:id, :animal_id, :observed_on, :notes, :deleted_at, :updated_at]
    },
    %{
      name: "inseminations",
      schema: Dairnexa.Reproduction.Insemination,
      view: :view_reproduction,
      fields: [
        :id,
        :animal_id,
        :inseminated_on,
        :method,
        :sire,
        :technician,
        :notes,
        :deleted_at,
        :updated_at
      ]
    },
    %{
      name: "pregnancy_checks",
      schema: Dairnexa.Reproduction.PregnancyCheck,
      view: :view_reproduction,
      fields: [
        :id,
        :animal_id,
        :insemination_id,
        :checked_on,
        :result,
        :method,
        :deleted_at,
        :updated_at
      ]
    },
    %{
      name: "calvings",
      schema: Dairnexa.Reproduction.Calving,
      view: :view_reproduction,
      fields: [
        :id,
        :animal_id,
        :insemination_id,
        :calf_id,
        :calved_on,
        :outcome,
        :calf_sex,
        :notes,
        :deleted_at,
        :updated_at
      ]
    },
    %{
      name: "sale_payments",
      schema: Dairnexa.Sales.SalePayment,
      view: :view_money,
      fields: [
        :id,
        :sale_id,
        :amount_cents,
        :paid_on,
        :source,
        :receipt,
        :deleted_at,
        :updated_at
      ]
    },
    %{
      name: "reminders",
      schema: Dairnexa.Reproduction.Reminder,
      view: :view_reproduction,
      fields: [:id, :animal_id, :kind, :due_on, :status, :updated_at]
    }
  ]

  def tables, do: @tables
end

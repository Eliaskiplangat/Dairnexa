defmodule Dairnexa.Accounts.Permissions do
  @moduledoc """
  Who may do what on a farm. Owners can do everything. This module is the one
  place to change when roles change.
  """

  @actions [
    :view_herd,
    :edit_herd,
    :delete_animal,
    :view_milk,
    :record_milk,
    :delete_milk,
    :view_reproduction,
    :record_reproduction,
    :view_money,
    :manage_money
  ]

  @role_actions %{
    worker: [
      :view_herd,
      :edit_herd,
      :view_milk,
      :record_milk,
      :view_reproduction,
      :record_reproduction
    ],
    vet: [:view_herd, :view_reproduction, :record_reproduction],
    coop_officer: [:view_milk]
  }

  def actions, do: @actions

  def can?(:owner, action) when action in @actions, do: true

  def can?(role, action) when action in @actions do
    action in Map.get(@role_actions, role, [])
  end
end

defmodule Dairnexa.PermissionsTest do
  use ExUnit.Case, async: true

  alias Dairnexa.Accounts.Permissions

  test "owners can do everything" do
    for action <- Permissions.actions(), do: assert(Permissions.can?(:owner, action))
  end

  test "workers record milk and edit the herd but cannot delete or see money" do
    assert Permissions.can?(:worker, :record_milk)
    assert Permissions.can?(:worker, :edit_herd)
    assert Permissions.can?(:worker, :record_reproduction)
    refute Permissions.can?(:worker, :delete_animal)
    refute Permissions.can?(:worker, :delete_milk)
    refute Permissions.can?(:worker, :view_money)
    refute Permissions.can?(:worker, :manage_money)
  end

  test "vets work with the herd and reproduction only" do
    assert Permissions.can?(:vet, :view_herd)
    assert Permissions.can?(:vet, :record_reproduction)
    refute Permissions.can?(:vet, :edit_herd)
    refute Permissions.can?(:vet, :record_milk)
    refute Permissions.can?(:vet, :view_money)
  end

  test "co-op officers can only view milk" do
    assert Permissions.can?(:coop_officer, :view_milk)
    refute Permissions.can?(:coop_officer, :view_herd)
    refute Permissions.can?(:coop_officer, :record_milk)
    refute Permissions.can?(:coop_officer, :view_money)
  end

  test "an unknown role can do nothing" do
    for action <- Permissions.actions(), do: refute(Permissions.can?(:stranger, action))
  end

  test "Clock.today/0 is a date within a day of UTC today" do
    diff = Date.diff(Dairnexa.Clock.today(), Date.utc_today())
    assert diff in [0, 1]
  end
end

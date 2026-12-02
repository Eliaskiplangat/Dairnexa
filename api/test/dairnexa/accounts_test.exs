defmodule Dairnexa.AccountsTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.Accounts

  describe "register_user/1" do
    test "normalizes Kenyan phone numbers" do
      {:ok, user} = Accounts.register_user(%{phone: "0712 345 678"})
      assert user.phone == "+254712345678"
    end

    test "rejects invalid phone numbers" do
      {:error, changeset} = Accounts.register_user(%{phone: "12345"})
      assert "must be a valid Kenyan phone number" in errors_on(changeset).phone
    end

    test "rejects duplicate phones, even in a different format" do
      {:ok, _} = Accounts.register_user(%{phone: "0712345678"})
      {:error, changeset} = Accounts.register_user(%{phone: "+254712345678"})
      assert "has already been taken" in errors_on(changeset).phone
    end
  end

  describe "create_farm/2" do
    test "creates the farm and makes the user its owner" do
      user = user_fixture()

      {:ok, %{farm: farm, membership: membership}} =
        Accounts.create_farm(user, %{name: "Kiplangat Dairy"})

      assert membership.role == :owner
      assert Accounts.get_membership(user.id, farm.id)
      assert [%{name: "Kiplangat Dairy"}] = Accounts.list_farms_for_user(user)
    end

    test "creates nothing when the farm is invalid" do
      user = user_fixture()
      assert {:error, :farm, _changeset, _} = Accounts.create_farm(user, %{name: ""})
      assert Accounts.list_farms_for_user(user) == []
    end
  end

  test "add_member/3 prevents adding the same user twice" do
    owner = user_fixture()
    farm = farm_fixture(owner)
    worker = user_fixture()

    assert {:ok, _} = Accounts.add_member(farm, worker, :worker)
    assert {:error, changeset} = Accounts.add_member(farm, worker, :worker)
    assert errors_on(changeset).farm_id != []
  end
end

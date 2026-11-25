defmodule Cheboin.Accounts do
  import Ecto.Query
  alias Ecto.Multi
  alias Cheboin.Repo
  alias Cheboin.Accounts.{Farm, Membership, User}

  def register_user(attrs) do
    %User{} |> User.changeset(attrs) |> Repo.insert()
  end

  def get_user_by_phone(phone) do
    Repo.get_by(User, phone: User.normalize_phone_number(phone))
  end

  @doc "Updates a profile. Only name and language can change; phone cannot."
  def update_user(%User{} = user, attrs) do
    attrs = Map.take(attrs, ["name", "language", :name, :language])
    user |> User.changeset(attrs) |> Repo.update()
  end

  @doc "Creates a farm and makes the user its owner, atomically."
  def create_farm(%User{} = user, attrs) do
    Multi.new()
    |> Multi.insert(:farm, Farm.changeset(%Farm{}, attrs))
    |> Multi.insert(:membership, fn %{farm: farm} ->
      Membership.changeset(%Membership{farm_id: farm.id, user_id: user.id}, %{role: :owner})
    end)
    |> Repo.transaction()
  end

  def add_member(%Farm{} = farm, %User{} = user, role) do
    %Membership{farm_id: farm.id, user_id: user.id}
    |> Membership.changeset(%{role: role})
    |> Repo.insert()
  end

  def get_membership(user_id, farm_id) do
    Repo.get_by(Membership, user_id: user_id, farm_id: farm_id)
  end

  def get_farm(id), do: Repo.get(Farm, id)

  def list_farms_for_user(%User{id: user_id}) do
    from(f in Farm,
      join: m in Membership,
      on: m.farm_id == f.id,
      where: m.user_id == ^user_id,
      order_by: f.name
    )
    |> Repo.all()
  end

  @doc "Returns `[{farm, role}]` for every farm the user belongs to."
  def list_farms_with_roles(%User{id: user_id}) do
    from(f in Farm,
      join: m in Membership,
      on: m.farm_id == f.id,
      where: m.user_id == ^user_id,
      order_by: f.name,
      select: {f, m.role}
    )
    |> Repo.all()
  end
end

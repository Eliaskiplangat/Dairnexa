defmodule DairnexaWeb.ApiSpecTest do
  use ExUnit.Case, async: true

  alias Dairnexa.Accounts.Permissions
  alias DairnexaWeb.ApiSpec

  @public_routes ["/api/openapi.json", "/api/docs"]

  # Spec paths look like /farms/{farm_id}/animals; router paths like /api/farms/:farm_id/animals
  defp spec_path(router_path) do
    router_path
    |> String.replace_prefix("/api", "")
    |> String.replace(~r/:(\w+)/, "{\\1}")
    |> String.trim_trailing("/")
  end

  defp router_operations do
    for %{verb: verb, path: path} <- DairnexaWeb.Router.__routes__(),
        String.starts_with?(path, "/api"),
        path not in @public_routes do
      {verb |> to_string() |> String.downcase(), spec_path(path)}
    end
  end

  defp spec_operations(spec) do
    for {path, methods} <- spec["paths"], {method, operation} <- methods do
      {method, path, operation}
    end
  end

  defp spec, do: ApiSpec.spec() |> Jason.encode!() |> Jason.decode!()

  defp refs(term) when is_map(term) do
    case term do
      %{"$ref" => ref} -> [ref]
      _ -> term |> Map.values() |> Enum.flat_map(&refs/1)
    end
  end

  defp refs(term) when is_list(term), do: Enum.flat_map(term, &refs/1)
  defp refs(_term), do: []

  test "every API route is described in the spec" do
    spec = spec()

    undocumented =
      for {method, path} <- router_operations(), get_in(spec, ["paths", path, method]) == nil do
        "#{String.upcase(method)} #{path}"
      end

    assert undocumented == [],
           "These routes are missing from DairnexaWeb.ApiSpec (add them, then run `mix dairnexa.openapi`): #{inspect(undocumented)}"
  end

  test "the spec does not describe routes that do not exist" do
    routes = MapSet.new(router_operations())

    invented =
      for {method, path, _operation} <- spec_operations(spec()), {method, path} not in routes do
        "#{String.upcase(method)} #{path}"
      end

    assert invented == []
  end

  test "every $ref points at something that exists" do
    spec = spec()

    broken =
      spec
      |> refs()
      |> Enum.uniq()
      |> Enum.reject(fn "#/components/" <> rest ->
        [kind, name] = String.split(rest, "/")
        get_in(spec, ["components", kind, name]) != nil
      end)

    assert broken == []
  end

  test "operation ids are unique" do
    ids = for {_method, _path, operation} <- spec_operations(spec()), do: operation["operationId"]
    assert length(ids) == length(Enum.uniq(ids))
  end

  test "only the login routes and the secret-protected M-Pesa callback are public" do
    public =
      for {method, path, op} <- spec_operations(spec()),
          not Map.has_key?(op, "security"),
          do: {method, path}

    assert Enum.sort(public) == [
             {"post", "/auth/otp"},
             {"post", "/auth/verify"},
             {"post", "/mpesa/callback/{secret}"}
           ]
  end

  test "every permission named in the spec is a real permission" do
    known = Enum.map(Permissions.actions(), &Atom.to_string/1)

    for {method, path, op} <- spec_operations(spec()), permission = op["x-permission"] do
      assert permission in known, "#{method} #{path} names unknown permission #{permission}"
      assert Map.has_key?(op["responses"], "403")
    end
  end

  test "docs/openapi.json is up to date" do
    path = Path.expand("../docs/openapi.json", File.cwd!())

    assert File.exists?(path), "docs/openapi.json is missing. Run `mix dairnexa.openapi`."

    assert Jason.decode!(File.read!(path)) == spec(),
           "docs/openapi.json is out of date. Run `mix dairnexa.openapi` and commit the result."
  end
end

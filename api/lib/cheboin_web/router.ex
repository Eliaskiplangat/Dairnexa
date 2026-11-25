defmodule CheboinWeb.Router do
  use CheboinWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :authenticated do
    plug CheboinWeb.Plugs.Authenticate
  end

  pipeline :farm_scoped do
    plug CheboinWeb.Plugs.FarmScope
  end

  # Public: login
  scope "/api", CheboinWeb do
    pipe_through :api

    post "/auth/otp", AuthController, :request_otp
    post "/auth/verify", AuthController, :verify_otp
  end

  # Signed in
  scope "/api", CheboinWeb do
    pipe_through [:api, :authenticated]

    get "/me", AuthController, :me
    patch "/me", AuthController, :update_me
    delete "/auth/session", AuthController, :logout

    get "/farms", FarmController, :index
    post "/farms", FarmController, :create
  end

  # Signed in AND a member of the farm in the URL.
  # Every farm resource goes here; controllers add per-role permissions.
  scope "/api/farms/:farm_id", CheboinWeb do
    pipe_through [:api, :authenticated, :farm_scoped]

    get "/", FarmController, :show

    resources "/animals", AnimalController, except: [:new, :edit]

    get "/milk", MilkController, :index
    post "/milk", MilkController, :create
    patch "/milk/:id", MilkController, :update
    delete "/milk/:id", MilkController, :delete

  # Signed in AND a member of the farm in the URL.
  # Every future farm resource (animals, milk, sales...) goes here.
  scope "/api/farms/:farm_id", CheboinWeb do
    pipe_through [:api, :authenticated, :farm_scoped]

    get "/", FarmController, :show
  end
end

defmodule DairnexaWeb.Router do
  use DairnexaWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :authenticated do
    plug DairnexaWeb.Plugs.Authenticate
  end

  pipeline :farm_scoped do
    plug DairnexaWeb.Plugs.FarmScope
  end

  # API description and interactive docs. Public, and outside the :api pipeline
  # because the docs page is HTML.
  scope "/api", DairnexaWeb do
    get "/openapi.json", OpenApiController, :spec
    get "/docs", OpenApiController, :docs
  end

  # Public: login
  scope "/api", DairnexaWeb do
    pipe_through :api

    post "/auth/otp", AuthController, :request_otp
    post "/auth/verify", AuthController, :verify_otp
    post "/mpesa/callback/:secret", PaymentController, :callback
  end

  # Signed in
  scope "/api", DairnexaWeb do
    pipe_through [:api, :authenticated]

    get "/me", AuthController, :me
    patch "/me", AuthController, :update_me
    delete "/auth/session", AuthController, :logout

    get "/farms", FarmController, :index
    post "/farms", FarmController, :create
  end

  # Signed in AND a member of the farm in the URL.
  # Every farm resource goes here; controllers add per-role permissions.
  scope "/api/farms/:farm_id", DairnexaWeb do
    pipe_through [:api, :authenticated, :farm_scoped]

    get "/", FarmController, :show

    # Herd and milk
    resources "/animals", AnimalController, except: [:new, :edit]

    get "/milk", MilkController, :index
    post "/milk", MilkController, :create
    patch "/milk/:id", MilkController, :update
    delete "/milk/:id", MilkController, :delete

    # Money (owner only)
    get "/buyers", BuyerController, :index
    post "/buyers", BuyerController, :create

    get "/sales", SaleController, :index
    post "/sales", SaleController, :create
    post "/sales/:id/payments", SaleController, :pay
    delete "/sales/:id", SaleController, :delete

    # M-Pesa
    post "/sales/:id/mpesa", PaymentController, :initiate
    get "/payments/:checkout_request_id", PaymentController, :status

    get "/expenses", ExpenseController, :index
    post "/expenses", ExpenseController, :create
    delete "/expenses/:id", ExpenseController, :delete
    post "/feed-purchases", ExpenseController, :create_feed

    get "/budgets", BudgetController, :show
    put "/budgets", BudgetController, :upsert

    get "/reports/monthly", ReportController, :monthly

    # Reproduction
    post "/heat-events", ReproductionController, :heat
    post "/inseminations", ReproductionController, :insemination
    post "/pregnancy-checks", ReproductionController, :pregnancy_check
    post "/calvings", ReproductionController, :calving

    get "/reminders", ReminderController, :index
    post "/reminders/:id/complete", ReminderController, :complete

    # Offline sync
    get "/sync/pull", SyncController, :pull
    post "/sync/push", SyncController, :push
  end
end

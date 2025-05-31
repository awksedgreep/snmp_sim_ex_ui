defmodule SnmpSimExUiWeb.Router do
  use SnmpSimExUiWeb, :router

  import SnmpSimExUiWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {SnmpSimExUiWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_user
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :api_authenticated do
    plug :accepts, ["json"]
    plug SnmpSimExUiWeb.ApiAuthPlug
  end


  scope "/", SnmpSimExUiWeb do
    pipe_through :browser

    get "/", PageController, :home
    live "/walk-files", WalkFileLive, :index
    live "/devices", DeviceLive, :index
    live "/dashboard", DashboardLive, :index
    live "/snmp-test", SnmpTestLive, :index
    live "/topology", TopologyLive, :index
    live "/custom-dashboard", CustomDashboardLive, :index
    live "/custom-dashboard/:dashboard_id", CustomDashboardLive, :show
  end

  # Public API routes (authentication)
  scope "/api/auth", SnmpSimExUiWeb.Api, as: :api do
    pipe_through :api

    post "/login", UserSessionController, :create
  end

  # Authenticated API routes
  scope "/api/auth", SnmpSimExUiWeb.Api, as: :api do
    pipe_through :api_authenticated

    delete "/logout", UserSessionController, :delete
    get "/validate", UserSessionController, :validate
  end

  # API routes for external integration
  scope "/api", SnmpSimExUiWeb.Api, as: :api do
    pipe_through :api_authenticated

    # System endpoints
    get "/system/status", SystemController, :status
    get "/system/statistics", SystemController, :statistics
    get "/system/health", SystemController, :health
    get "/system/metrics", SystemController, :metrics
    get "/system/alerts", SystemController, :alerts
    
    # Scheduler endpoints
    get "/system/jobs", SystemController, :jobs
    post "/system/jobs", SystemController, :create_job
    delete "/system/jobs/:id", SystemController, :cancel_job

    # Device management endpoints
    resources "/devices", DeviceController, except: [:new, :edit]
    post "/devices/:id/start", DeviceController, :start
    post "/devices/:id/stop", DeviceController, :stop
    post "/devices/:id/restart", DeviceController, :restart
    get "/devices/:id/performance_metrics", DeviceController, :performance_metrics
    
    post "/devices/bulk", DeviceController, :bulk_action
    get "/devices/groups", DeviceController, :groups
    get "/devices/groups/:group_name", DeviceController, :group_devices

    # Walk file endpoints
    resources "/walk_files", WalkFileController, except: [:new, :edit]
    post "/walk_files/:id/parse", WalkFileController, :parse
    get "/walk_files/:id/download", WalkFileController, :download
    get "/walk_files/:id/statistics", WalkFileController, :statistics

    # Webhook endpoints
    resources "/webhooks", WebhookController, except: [:new, :edit, :update]
    post "/webhooks/:id/test", WebhookController, :test
    get "/webhooks/events", WebhookController, :available_events

    # Analytics endpoints
    get "/analytics/capacity_insights", AnalyticsController, :capacity_insights
    get "/analytics/performance_trends/:device_id", AnalyticsController, :performance_trends
    get "/analytics/system", AnalyticsController, :system_analytics
    get "/analytics/growth_projections/:metric_type", AnalyticsController, :growth_projections
    get "/analytics/resource_forecast", AnalyticsController, :resource_forecast
    get "/analytics/usage_patterns", AnalyticsController, :usage_patterns
    get "/analytics/device_usage/:device_id", AnalyticsController, :device_usage_patterns
    get "/analytics/peak_usage", AnalyticsController, :peak_usage_analysis
    get "/analytics/anomalies", AnalyticsController, :usage_anomalies
    get "/analytics/usage_report", AnalyticsController, :usage_report
    
    # Analytics data recording endpoints
    post "/analytics/metrics", AnalyticsController, :record_metric
    post "/analytics/usage", AnalyticsController, :record_usage
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:snmp_sim_ex_ui, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: SnmpSimExUiWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/", SnmpSimExUiWeb do
    pipe_through [:browser, :redirect_if_user_is_authenticated]

    live_session :redirect_if_user_is_authenticated,
      on_mount: [{SnmpSimExUiWeb.UserAuth, :redirect_if_user_is_authenticated}] do
      live "/users/register", UserRegistrationLive, :new
      live "/users/log_in", UserLoginLive, :new
      live "/users/reset_password", UserForgotPasswordLive, :new
      live "/users/reset_password/:token", UserResetPasswordLive, :edit
    end

    post "/users/log_in", UserSessionController, :create
  end

  scope "/", SnmpSimExUiWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{SnmpSimExUiWeb.UserAuth, :ensure_authenticated}] do
      live "/users/settings", UserSettingsLive, :edit
      live "/users/settings/confirm_email/:token", UserSettingsLive, :confirm_email
    end
  end

  scope "/", SnmpSimExUiWeb do
    pipe_through [:browser]

    delete "/users/log_out", UserSessionController, :delete

    live_session :current_user,
      on_mount: [{SnmpSimExUiWeb.UserAuth, :mount_current_user}] do
      live "/users/confirm/:token", UserConfirmationLive, :edit
      live "/users/confirm", UserConfirmationInstructionsLive, :new
    end
  end
end

defmodule CheboinWeb.OpenApiController do
  use CheboinWeb, :controller

  # Interactive docs: loads Swagger UI from a CDN, so it needs internet access.
  @docs_page """
  <!doctype html>
  <html lang="en">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      <title>Cheboin Dairy API</title>
      <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui.css" />
    </head>
    <body>
      <div id="swagger-ui"></div>
      <script src="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui-bundle.js"></script>
      <script>
        window.ui = SwaggerUIBundle({ url: "/api/openapi.json", dom_id: "#swagger-ui" });
      </script>
    </body>
  </html>
  """

  @doc "GET /api/openapi.json: the machine-readable API description (public)."
  def spec(conn, _params), do: json(conn, CheboinWeb.ApiSpec.spec())

  @doc "GET /api/docs: interactive API docs (public)."
  def docs(conn, _params) do
    conn
    |> put_resp_content_type("text/html")
    |> send_resp(200, @docs_page)
  end
end

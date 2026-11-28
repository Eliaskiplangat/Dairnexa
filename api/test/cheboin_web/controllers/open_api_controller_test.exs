defmodule CheboinWeb.OpenApiControllerTest do
  use CheboinWeb.ConnCase, async: true

  @allowed_origin "https://app.example.test"

  describe "GET /api/openapi.json" do
    test "is public and returns an OpenAPI document", %{conn: conn} do
      resp = conn |> get("/api/openapi.json") |> json_response(200)

      assert resp["openapi"] == "3.0.3"
      assert resp["info"]["title"] == "Cheboin Dairy API"
      assert map_size(resp["paths"]) > 20
      assert resp["components"]["securitySchemes"]["bearerAuth"]["scheme"] == "bearer"
    end
  end

  describe "GET /api/docs" do
    test "is public and serves a page that loads the spec, even for a browser", %{conn: conn} do
      html =
        conn
        |> put_req_header("accept", "text/html")
        |> get("/api/docs")
        |> html_response(200)

      assert html =~ "swagger-ui"
      assert html =~ "/api/openapi.json"
    end
  end

  describe "CORS" do
    test "an allowed origin can call the API from the browser", %{conn: conn} do
      conn =
        conn
        |> put_req_header("origin", @allowed_origin)
        |> get("/api/openapi.json")

      assert get_resp_header(conn, "access-control-allow-origin") == [@allowed_origin]
    end

    test "an allowed origin's preflight is answered before the router", %{conn: conn} do
      conn =
        conn
        |> put_req_header("origin", @allowed_origin)
        |> put_req_header("access-control-request-method", "POST")
        |> put_req_header("access-control-request-headers", "authorization, content-type")
        |> options("/api/farms")

      assert conn.status == 204
      assert get_resp_header(conn, "access-control-allow-origin") == [@allowed_origin]
      assert [headers] = get_resp_header(conn, "access-control-allow-headers")
      assert headers =~ "authorization"
    end

    test "another origin gets no CORS headers", %{conn: conn} do
      conn =
        conn
        |> put_req_header("origin", "https://evil.example")
        |> get("/api/openapi.json")

      assert get_resp_header(conn, "access-control-allow-origin") == []
    end
  end
end

defmodule LbframeWeb.FunnelSettingsController do
  use PlausibleWeb, :controller

  alias Lbframe.Funnels
  alias Plausible.Goals

  plug(PlausibleWeb.RequireAccountPlug)
  plug(PlausibleWeb.Plugs.AuthorizeSiteAccess, [:owner, :admin, :editor, :super_admin])

  def index(conn, _params), do: render_settings(conn)

  def create(conn, params) do
    attrs = form_params(params)
    site = conn.assigns.site

    case Funnels.create(site, attrs) do
      {:ok, _funnel} -> saved(conn, "Funnel created")
      {:error, :not_found} -> not_found(conn)
      {:error, changeset} -> invalid(conn, :new, attrs, changeset)
    end
  end

  def update(conn, %{"id" => id} = params) do
    attrs = form_params(params)
    site = conn.assigns.site

    case Funnels.update(site, id, attrs) do
      {:ok, _funnel} -> saved(conn, "Funnel updated")
      {:error, :not_found} -> not_found(conn)
      {:error, changeset} -> invalid(conn, id, attrs, changeset)
    end
  end

  def delete(conn, %{"id" => id}) do
    case Funnels.delete(conn.assigns.site, id) do
      {:ok, _funnel} -> saved(conn, "Funnel deleted")
      {:error, :not_found} -> not_found(conn)
    end
  end

  defp form_params(params) do
    case params["funnel"] do
      %{"goal_ids" => ids} = attrs when is_list(ids) ->
        Map.put(attrs, "goal_ids", Enum.reject(ids, &(&1 == "")))

      _ ->
        %{}
    end
  end

  defp saved(conn, message) do
    conn
    |> put_flash(:success, message)
    |> redirect(to: Funnels.settings_path(conn.assigns.site))
  end

  defp not_found(conn) do
    conn
    |> put_flash(:error, "Funnel not found")
    |> redirect(to: Funnels.settings_path(conn.assigns.site))
  end

  defp invalid(conn, form, attrs, changeset) do
    errors =
      Enum.map(changeset.errors, fn {field, error} ->
        message = PlausibleWeb.Live.Components.Form.translate_error(error)
        if field == :name, do: "Name #{message}", else: message
      end)

    conn
    |> put_status(:unprocessable_entity)
    |> render_settings(%{form: form, attrs: attrs, errors: errors})
  end

  defp render_settings(conn, invalid \\ nil) do
    site = conn.assigns.site

    conn
    |> put_view(html: LbframeWeb.FunnelSettingsHTML)
    |> render(:index,
      site: site,
      path: Funnels.settings_path(site),
      definitions: Funnels.list(site),
      goals: Goals.for_site(site),
      invalid: invalid,
      layout: {PlausibleWeb.LayoutView, "site_settings.html"}
    )
  end
end

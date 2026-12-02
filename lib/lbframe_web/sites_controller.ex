defmodule LbframeWeb.SitesController do
  use PlausibleWeb, :controller

  import Ecto.Query

  alias Lbframe.SitesAPI
  alias Plausible.{Goal, Goals, Pagination, Props, Repo, Site, Sites}
  alias PlausibleWeb.Api.Helpers, as: API

  plug(:authorize_team when action != :guests_unavailable)

  def index(conn, params) do
    paginated(
      conn,
      params,
      SitesAPI.sites_query(conn.assigns.api_team),
      :sites,
      &SitesAPI.summary/1
    )
  end

  def teams(conn, params) do
    team = conn.assigns.api_team
    team_id = team && team.id

    query =
      from(t in Plausible.Teams.Team, where: t.id == ^(team_id || 0), order_by: [desc: t.id])

    paginated(conn, params, query, :teams, fn team ->
      %{id: team.identifier, name: team.name || "My Personal Sites", api_available: true}
    end)
  end

  def show(conn, params), do: site_action(conn, params, :read, &SitesAPI.get_site/1)

  def guests_unavailable(conn, _params) do
    conn
    |> put_status(:not_implemented)
    |> json(%{error: "Guest provisioning is not implemented in this build."})
  end

  def create(conn, params) do
    result = SitesAPI.create_site(conn.assigns.current_user, conn.assigns.api_team, params)
    respond(conn, SitesAPI.cache_provisioned_site(result))
  end

  def update(conn, params) do
    result =
      SitesAPI.with_site(
        conn.assigns.api_team,
        params["site_id"],
        :write,
        &SitesAPI.update_site(&1, params)
      )

    respond(conn, SitesAPI.cache_provisioned_site(result))
  end

  def delete(conn, params) do
    site_action(conn, params, :write, fn site ->
      with {:ok, _} <- Site.Removal.run(site), do: {:ok, %{deleted: "true"}}
    end)
  end

  def goals(conn, params) do
    case pagination_params(params) do
      {:ok, paging} ->
        site_action(conn, params, :read, fn site ->
          query = Goals.for_site_query(site, preload_funnels?: false)
          {:ok, page(query, paging, :goals, &goal_json/1)}
        end)

      error ->
        respond(conn, error)
    end
  rescue
    error in ArgumentError ->
      if Exception.message(error) == "invalid cursor",
        do: API.bad_request(conn, "Invalid pagination cursor."),
        else: reraise(error, __STACKTRACE__)
  end

  def put_goal(conn, params) do
    site_action(conn, params, :write, fn site ->
      with {:ok, goal} <- SitesAPI.put_goal(site, params) do
        response =
          goal |> goal_json() |> Map.delete(:custom_props) |> Map.put(:domain, site.domain)

        {:ok, response}
      end
    end)
  end

  def delete_goal(conn, %{"goal_id" => raw_id} = params) do
    site_action(conn, params, :write, fn site ->
      with {id, ""} when id > 0 and id <= 9_223_372_036_854_775_807 <- Integer.parse(raw_id),
           :ok <- Goals.delete(id, site) do
        {:ok, %{deleted: "true"}}
      else
        _ -> {:error, :not_found}
      end
    end)
  end

  def shared_link(conn, params) do
    site_action(conn, params, :write, fn site ->
      case params["name"] do
        name when is_binary(name) and name != "" ->
          with {:ok, link} <- get_or_create_link(site, name) do
            {:ok, %{name: link.name, url: Sites.shared_link_url(site, link)}}
          end

        _ ->
          {:error, {:missing, "name"}}
      end
    end)
  end

  defp get_or_create_link(site, name) do
    case Repo.get_by(Site.SharedLink, site_id: site.id, name: name) do
      nil -> Sites.create_shared_link(site, name, skip_feature_check?: true)
      link -> {:ok, link}
    end
  end

  def custom_props(conn, params) do
    site_action(conn, params, :read, fn site ->
      {:ok, %{custom_properties: Enum.map(site.allowed_event_props || [], &%{property: &1})}}
    end)
  end

  def put_custom_prop(conn, params) do
    site_action(conn, params, :write, fn site ->
      case params["property"] do
        property when is_binary(property) ->
          with {:ok, _site} <- Props.allow(site, property), do: {:ok, %{created: true}}

        _ ->
          {:error, {:missing, "property"}}
      end
    end)
  end

  def delete_custom_prop(conn, %{"property" => parts} = params) do
    site_action(conn, params, :write, fn site ->
      with {:ok, _site} <- Props.disallow(site, Enum.join(parts, "/")),
           do: {:ok, %{deleted: true}}
    end)
  end

  defp authorize_team(conn, _opts) do
    permission =
      case action_name(conn) do
        action when action in [:index, :teams, :show, :goals, :custom_props] -> :read
        action when action in [:delete, :delete_goal, :delete_custom_prop] -> :delete
        _ -> :write
      end

    case SitesAPI.authorize(
           conn.assigns.current_user,
           conn.assigns.current_team,
           conn.params["team_id"],
           permission
         ) do
      {:ok, team} -> assign(conn, :api_team, team)
      error -> respond(conn, error)
    end
  end

  defp site_action(conn, params, mode, action) do
    respond(conn, SitesAPI.with_site(conn.assigns.api_team, params["site_id"], mode, action))
  end

  defp goal_json(goal) do
    %{
      id: to_string(goal.id),
      goal_type: Goal.type(goal),
      display_name: Goal.display_name(goal),
      event_name: goal.event_name,
      page_path: goal.page_path,
      custom_props: goal.custom_props
    }
  end

  defp paginated(conn, params, query, key, map) do
    case pagination_params(params) do
      {:ok, paging} -> json(conn, page(query, paging, key, map))
      error -> respond(conn, error)
    end
  rescue
    error in ArgumentError ->
      if Exception.message(error) == "invalid cursor",
        do: API.bad_request(conn, "Invalid pagination cursor."),
        else: reraise(error, __STACKTRACE__)
  end

  defp pagination_params(params) do
    paging = Map.take(params, ~w(after before limit))

    limit = to_string_if_integer(Map.get(paging, "limit", "100"))

    valid_cursors? =
      Enum.all?(Map.take(paging, ~w(after before)), fn {_key, cursor} -> is_binary(cursor) end) and
        not (Map.has_key?(paging, "after") and Map.has_key?(paging, "before"))

    with true <- valid_cursors?,
         true <- is_binary(limit),
         {number, ""} when number in 1..100 <- Integer.parse(limit) do
      {:ok, Map.put(paging, "limit", number)}
    else
      _ -> {:error, :invalid_pagination}
    end
  end

  defp to_string_if_integer(value) when is_integer(value), do: Integer.to_string(value)
  defp to_string_if_integer(value), do: value

  defp page(query, paging, key, mapper) do
    page = Pagination.paginate(query, paging, cursor_fields: [{:id, :desc}], limit: 100)

    %{
      key => Enum.map(page.entries, mapper),
      :meta => Map.take(page.metadata, [:after, :before, :limit])
    }
  end

  defp respond(conn, {:ok, response}), do: json(conn, response)

  defp respond(conn, {:error, {:missing, field}}),
    do: API.bad_request(conn, "Missing required parameter: #{field}.")

  defp respond(conn, {:error, %Ecto.Changeset{} = changeset}) do
    errors =
      Enum.map_join(changeset.errors, "; ", fn {field, {message, opts}} ->
        "#{field} #{PlausibleWeb.Live.Components.Form.translate_error({message, opts})}"
      end)

    API.bad_request(conn, errors)
  end

  defp respond(conn, {:error, :permission_denied}),
    do: API.not_enough_permissions(conn, "You do not have permission to access this resource.")

  defp respond(conn, {:error, :not_found}), do: API.not_found(conn, "Resource not found.")

  defp respond(conn, {:error, :invalid_goal_type}),
    do: API.bad_request(conn, "goal_type must be event or page.")

  defp respond(conn, {:error, :invalid_pagination}),
    do: API.bad_request(conn, "Invalid pagination parameters.")

  defp respond(conn, {:error, :invalid_tracker_config}),
    do: API.bad_request(conn, "Invalid tracker_script_configuration.")

  defp respond(conn, {:error, :upgrade_required}),
    do: API.payment_required(conn, "This operation is unavailable for this site.")

  defp respond(conn, {:error, _reason}),
    do: API.bad_request(conn, "The operation could not be completed.")
end

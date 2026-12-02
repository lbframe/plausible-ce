defmodule Lbframe.SitesAPI do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Changeset
  alias Plausible.{Auth, Goal, Goals, Repo, Site, Sites, Teams}
  alias Plausible.Teams.Memberships
  alias PlausibleWeb.Tracker

  # Stats API keys also support Billing members for team-scoped reads.
  @key_roles [:owner, :admin, :editor, :billing]
  @write_roles [:owner, :admin, :editor]
  @tracker_fields ~w(installation_type track_404_pages hash_based_routing outbound_links
                     file_downloads revenue_tracking tagged_events form_submissions pageview_props)a
  @tracker_params Enum.map(@tracker_fields, &Atom.to_string/1)

  def can_create_key?(_user, nil), do: true

  def can_create_key?(user, team) do
    case Memberships.team_role(team, user) do
      {:ok, role} -> role in @key_roles
      _ -> false
    end
  end

  def create_key(user, nil, name, key, persist) do
    Repo.transact(fn ->
      case Teams.get_or_create(user) do
        {:ok, team} -> create_key(user, team, name, key, persist)
        {:error, _} -> {:error, :permission_denied}
      end
    end)
  end

  def create_key(user, team, name, key, persist) do
    cond do
      not can_create_key?(user, team) ->
        {:error, :permission_denied}

      is_nil(key) or (is_binary(key) and byte_size(key) >= 6) ->
        persist.(user, team, name, key)

      true ->
        changeset =
          %Auth.ApiKey{type: "sites_api"}
          |> Auth.ApiKey.changeset(team, %{name: name, user_id: user.id})
          |> Changeset.add_error(:key, "Use the generated key")

        {:error, %{changeset | action: :insert}}
    end
  end

  def authorize(user, nil, requested, :read) do
    # Older Stats API keys lack a team. Confine provisioning reads to the owner's personal team.
    case Teams.get_owned_team(user, only_not_setup?: true) do
      {:ok, team} -> authorize(user, team, requested, :read)
      {:error, _} when is_nil(requested) -> {:ok, nil}
      {:error, _} -> {:error, :permission_denied}
    end
  end

  def authorize(user, %Teams.Team{} = team, requested, permission)
      when is_nil(requested) or requested == team.identifier do
    with {:ok, role} <- Memberships.team_role(team, user),
         true <- allowed?(role, permission) do
      {:ok, team}
    else
      _ -> {:error, :permission_denied}
    end
  end

  def authorize(_user, _team, _requested, _permission), do: {:error, :permission_denied}

  defp allowed?(role, :read), do: role in @key_roles
  defp allowed?(role, :write), do: role in @write_roles
  defp allowed?(role, :delete), do: role == :owner

  def sites_query(nil), do: from(s in Site, where: false, order_by: [desc: s.id])

  def sites_query(team) do
    from(s in Site.regular(), where: s.team_id == ^team.id, order_by: [desc: s.id])
  end

  def with_site(_team, domain, _mode, _operation) when not is_binary(domain) or domain == "",
    do: {:error, {:missing, "site_id"}}

  def with_site(nil, _domain, _mode, _operation), do: {:error, :not_found}

  def with_site(team, domain, mode, operation) do
    query =
      team
      |> sites_query()
      |> where([s], s.domain == ^domain or s.domain_changed_from == ^domain)

    case mode do
      :read -> run_site_operation(query, operation)
      :write -> Repo.transact(fn -> run_site_operation(lock(query, "FOR UPDATE"), operation) end)
    end
  end

  defp run_site_operation(query, operation) do
    case Repo.one(query) do
      %Site{} = site -> operation.(site)
      nil -> {:error, :not_found}
    end
  end

  def create_site(user, team, params) do
    attrs = Map.take(params, ["domain", "timezone"])

    attrs =
      if attrs["timezone"] in [nil, ""],
        do: Map.put(attrs, "timezone", "Etc/UTC"),
        else: attrs

    Repo.transact(fn ->
      with {:ok, config} <- tracker_params(params),
           {:ok, %{site: site}} <- Sites.create(user, attrs, team),
           {:ok, tracker} <- Tracker.get_or_create_tracker_script_configuration(site, config) do
        {:ok, details(site, tracker)}
      else
        {:error, _step, reason, _context} -> {:error, reason}
        error -> error
      end
    end)
  end

  def put_goal(site, %{"goal_type" => "event", "event_name" => name} = params)
      when is_binary(name),
      do: put_goal(site, params, :event_name)

  def put_goal(site, %{"goal_type" => "page", "page_path" => path} = params)
      when is_binary(path),
      do: put_goal(site, params, :page_path)

  def put_goal(_site, %{"goal_type" => "event"}), do: {:error, {:missing, "event_name"}}
  def put_goal(_site, %{"goal_type" => "page"}), do: {:error, {:missing, "page_path"}}
  def put_goal(_site, _params), do: {:error, :invalid_goal_type}

  defp put_goal(site, params, field) do
    attrs =
      params
      |> Map.take([Atom.to_string(field), "display_name", "custom_props"])
      |> Map.update("custom_props", %{}, fn
        nil -> %{}
        props -> props
      end)

    changeset = Goal.changeset(%Goal{site_id: site.id}, attrs)

    if changeset.valid? do
      key = goal_lookup(changeset, field)

      case Repo.get_by(Goal, [{:site_id, site.id} | key]) do
        nil -> Goals.create(site, attrs)
        goal -> {:ok, goal}
      end
    else
      {:error, changeset}
    end
  end

  defp goal_lookup(changeset, :event_name) do
    [
      event_name: Changeset.get_field(changeset, :event_name),
      custom_props: Changeset.get_field(changeset, :custom_props)
    ]
  end

  defp goal_lookup(changeset, :page_path) do
    [page_path: Changeset.get_field(changeset, :page_path), scroll_threshold: -1]
  end

  def get_site(site) do
    with {:ok, tracker} <- Tracker.get_or_create_tracker_script_configuration(site) do
      {:ok, details(site, tracker)}
    end
  end

  def update_site(site, params) do
    with {:ok, config} <- tracker_params(params),
         {:ok, site} <- maybe_change_domain(site, Map.fetch(params, "domain")),
         {:ok, tracker} <- update_tracker(site, config, Map.has_key?(params, "domain")) do
      {:ok, details(site, tracker)}
    end
  end

  defp maybe_change_domain(site, :error), do: {:ok, site}
  defp maybe_change_domain(site, {:ok, domain}) when domain == site.domain, do: {:ok, site}
  defp maybe_change_domain(site, {:ok, domain}), do: Site.Domain.change(site, domain)

  defp update_tracker(site, config, false) when map_size(config) == 0,
    do: Tracker.get_or_create_tracker_script_configuration(site)

  defp update_tracker(site, config, _refresh?),
    do: Tracker.update_script_configuration(site, config, :installation)

  defp tracker_params(params) do
    case Map.fetch(params, "tracker_script_configuration") do
      :error ->
        {:ok, %{}}

      {:ok, %{} = config} ->
        config = Map.take(config, @tracker_params)

        if Enum.all?(config, &valid_tracker_param?/1) do
          {:ok, config}
        else
          {:error, :invalid_tracker_config}
        end

      _ ->
        {:error, :invalid_tracker_config}
    end
  end

  defp valid_tracker_param?({"installation_type", type}),
    do: type in [nil, "manual", "wordpress", "gtm", "npm"]

  defp valid_tracker_param?({_key, value}), do: is_boolean(value)

  # The ingestion gate reads from the site cache. Publish only after commit so
  # an API client can send events immediately after provisioning a domain.
  def cache_provisioned_site({:ok, %{domain: domain}} = result) do
    if Plausible.Cache.enabled?() do
      case Site.Cache.get_from_source(domain) do
        %Site{} = site -> Site.Cache.put(domain, site)
        nil -> :ok
      end
    end

    result
  end

  def cache_provisioned_site(error), do: error

  def summary(site), do: Map.take(site, [:domain, :timezone])

  defp details(site, tracker) do
    summary(site)
    |> Map.put(:custom_properties, site.allowed_event_props || [])
    |> Map.put(:tracker_script_configuration, Map.take(tracker, [:id | @tracker_fields]))
  end
end

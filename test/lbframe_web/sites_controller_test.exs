defmodule LbframeWeb.SitesControllerTest do
  use PlausibleWeb.ConnCase, async: true

  alias Plausible.{Auth, Repo}

  @moduletag :ce_build_only
  @sites "/api/v1/sites"

  setup do
    owner = insert(:user)
    team = insert(:team, hourly_api_request_limit: 100) |> Repo.reload!()
    insert(:team_membership, user: owner, team: team, role: :owner)
    {:ok, key} = Auth.create_sites_api_key(owner, team, "Provisioning", nil)
    %{owner: owner, team: team, key: key}
  end

  test "requires a valid key and accepts Stats keys for reads only", %{
    conn: conn,
    team: team,
    owner: owner
  } do
    assert %{"error" => _} = conn |> get(@sites) |> json_response(401)
    assert %{"error" => _} = conn |> bearer("invalid") |> get(@sites) |> json_response(401)

    stats_key = insert(:api_key, team: team, user: owner)
    conn = bearer(conn, stats_key.key)

    assert %{"sites" => [], "meta" => %{"limit" => 100}} =
             conn |> get(@sites) |> json_response(200)

    assert %{"error" => _} =
             conn |> post(@sites, %{domain: "scope.example"}) |> json_response(401)
  end

  test "site CRUD, tracker configuration, duplicate and malformed inputs", %{
    conn: conn,
    key: key,
    team: team
  } do
    conn = bearer(conn, key.key)
    domain = "provision.example"

    assert %{
             "domain" => ^domain,
             "timezone" => "Etc/UTC",
             "custom_properties" => [],
             "tracker_script_configuration" => %{"id" => tracker_id, "outbound_links" => true}
           } =
             conn
             |> post(@sites, %{
               domain: domain,
               tracker_script_configuration: %{outbound_links: true}
             })
             |> json_response(200)

    assert %{"teams" => [%{"id" => identifier}]} =
             conn |> get("#{@sites}/teams") |> json_response(200)

    assert identifier == team.identifier
    assert %{"error" => _} = conn |> post(@sites, %{domain: domain}) |> json_response(400)

    assert %{"error" => _} =
             conn
             |> post(@sites, %{domain: "wrong.example", timezone: "Europe/Unknown"})
             |> json_response(400)

    assert %{"domain" => ^domain, "tracker_script_configuration" => %{"id" => ^tracker_id}} =
             conn |> get("#{@sites}/#{domain}") |> json_response(200)

    assert %{"error" => _} =
             conn
             |> put("#{@sites}/#{domain}", %{
               domain: "rollback.example",
               tracker_script_configuration: true
             })
             |> json_response(400)

    assert %{
             "domain" => "renamed.example",
             "tracker_script_configuration" => %{
               "id" => ^tracker_id,
               "outbound_links" => true,
               "file_downloads" => true
             }
           } =
             conn
             |> put("#{@sites}/#{domain}", %{
               domain: "renamed.example",
               tracker_script_configuration: %{file_downloads: true}
             })
             |> json_response(200)

    assert %{"sites" => [%{"domain" => "renamed.example", "timezone" => "Etc/UTC"}]} =
             conn |> get(@sites) |> json_response(200)

    assert %{"deleted" => "true"} =
             conn |> delete("#{@sites}/renamed.example") |> json_response(200)

    assert %{"error" => _} = conn |> get("#{@sites}/renamed.example") |> json_response(404)
  end

  test "site and goal cursor pagination and goal CRUD", %{conn: conn, key: key, team: team} do
    conn = bearer(conn, key.key)
    insert(:site, team: team, domain: "older.example")
    site = insert(:site, team: team, domain: "newer.example")

    assert %{
             "sites" => [%{"domain" => "newer.example"}],
             "meta" => %{"after" => next, "before" => nil}
           } =
             conn |> get(@sites, %{limit: 1}) |> json_response(200)

    assert %{
             "sites" => [%{"domain" => "older.example"}],
             "meta" => %{"before" => previous, "after" => nil}
           } =
             conn |> get(@sites, %{limit: 1, after: next}) |> json_response(200)

    assert %{"sites" => [%{"domain" => "newer.example"}]} =
             conn |> get(@sites, %{limit: 1, before: previous}) |> json_response(200)

    assert %{"error" => _} = conn |> get(@sites, %{after: "bad-cursor"}) |> json_response(400)

    params = %{site_id: site.domain, goal_type: "event", event_name: "Signup"}

    assert %{
             "id" => goal_id,
             "goal_type" => "event",
             "display_name" => "Signup",
             "page_path" => nil
           } =
             conn |> put("#{@sites}/goals", params) |> json_response(200)

    assert %{"id" => ^goal_id} = conn |> put("#{@sites}/goals", params) |> json_response(200)

    assert %{"goal_type" => "page", "event_name" => nil} =
             conn
             |> put("#{@sites}/goals", %{
               site_id: site.domain,
               goal_type: "page",
               page_path: "/pricing/*"
             })
             |> json_response(200)

    assert %{
             "goals" => [%{"goal_type" => "page", "custom_props" => %{}}],
             "meta" => %{"after" => next}
           } =
             conn
             |> get("#{@sites}/goals", %{site_id: site.domain, limit: 1})
             |> json_response(200)

    assert %{"goals" => [%{"id" => ^goal_id}]} =
             conn
             |> get("#{@sites}/goals", %{site_id: site.domain, limit: 1, after: next})
             |> json_response(200)

    assert %{"deleted" => "true"} =
             conn
             |> delete("#{@sites}/goals/#{goal_id}", %{site_id: site.domain})
             |> json_response(200)

    assert %{"error" => _} =
             conn
             |> put("#{@sites}/goals", %{site_id: site.domain, goal_type: "unknown"})
             |> json_response(400)

    assert %{"error" => "Missing required parameter: event_name."} =
             conn
             |> put("#{@sites}/goals", %{site_id: site.domain, goal_type: "event"})
             |> json_response(400)

    assert %{"error" => _} = conn |> get("#{@sites}/goals") |> json_response(400)

    assert %{"error" => _} =
             conn |> delete("#{@sites}/goals/1e9", %{site_id: site.domain}) |> json_response(404)
  end

  test "distinct custom-property goals are idempotent and ambiguous display names are rejected",
       %{conn: conn, key: key, team: team} do
    conn = bearer(conn, key.key)
    site = insert(:site, team: team, domain: "props.example")

    pro = %{
      site_id: site.domain,
      goal_type: "event",
      event_name: "Purchase",
      custom_props: %{plan: "pro"},
      display_name: "Pro purchase"
    }

    basic = %{pro | custom_props: %{plan: "basic"}, display_name: "Basic purchase"}

    assert %{"id" => pro_id} = conn |> put("#{@sites}/goals", pro) |> json_response(200)
    assert %{"id" => basic_id} = conn |> put("#{@sites}/goals", basic) |> json_response(200)
    assert basic_id != pro_id
    assert %{"id" => ^pro_id} = conn |> put("#{@sites}/goals", pro) |> json_response(200)

    assert %{"error" => _} =
             conn
             |> put("#{@sites}/goals", %{pro | event_name: "Conflicting name"})
             |> json_response(400)
  end

  test "keys stay inside their team and lose access when the owner leaves", %{
    conn: conn,
    key: key,
    team: team,
    owner: owner
  } do
    foreign_team = insert(:team) |> Repo.reload!()
    foreign_site = insert(:site, team: foreign_team, domain: "foreign.example")
    insert(:team_membership, team: foreign_team, user: owner, role: :admin)
    conn = bearer(conn, key.key)

    assert %{"error" => _} = conn |> get("#{@sites}/#{foreign_site.domain}") |> json_response(404)

    assert %{"error" => _} =
             conn
             |> post(@sites, %{domain: "new.example", team_id: foreign_team.identifier})
             |> json_response(403)

    membership = Repo.get_by!(Plausible.Teams.Membership, team_id: team.id, user_id: owner.id)
    Repo.delete!(membership)
    assert %{"error" => _} = conn |> get(@sites) |> json_response(403)
  end

  test "editors can provision but only owners can delete and viewers cannot create keys", %{
    conn: conn,
    team: team
  } do
    user = insert(:user)
    site = insert(:site, team: team, domain: "editor.example")
    membership = insert(:team_membership, team: team, user: user, role: :editor)
    {:ok, key} = Auth.create_sites_api_key(user, team, "Editor", nil)
    conn = bearer(conn, key.key)

    assert %{"domain" => "updated.example"} =
             conn
             |> put("#{@sites}/#{site.domain}", %{domain: "updated.example"})
             |> json_response(200)

    assert %{"error" => _} = conn |> delete("#{@sites}/updated.example") |> json_response(403)

    membership |> Ecto.Changeset.change(role: :viewer) |> Repo.update!()
    assert {:error, :permission_denied} = Auth.create_sites_api_key(user, team, "Viewer", nil)
    assert %{"error" => _} = conn |> get(@sites) |> json_response(403)
  end

  test "Billing can create Stats and Sites keys for reads but cannot provision", %{
    conn: conn,
    team: team
  } do
    user = insert(:user)
    site = insert(:site, team: team, domain: "billing.example")
    insert(:team_membership, team: team, user: user, role: :billing)

    assert {:ok, stats_key} = Auth.create_stats_api_key(user, team, "Stats", nil)
    assert {:ok, sites_key} = Auth.create_sites_api_key(user, team, "Sites", nil)

    for key <- [stats_key, sites_key] do
      api = bearer(conn, key.key)

      assert %{"domain" => "billing.example"} =
               api |> get("#{@sites}/#{site.domain}") |> json_response(200)

      assert %{"goals" => []} =
               api |> get("#{@sites}/goals", %{site_id: site.domain}) |> json_response(200)

      assert %{"custom_properties" => []} =
               api |> get("#{@sites}/custom-props", %{site_id: site.domain}) |> json_response(200)
    end

    assert %{"error" => _} =
             conn
             |> bearer(sites_key.key)
             |> put("#{@sites}/#{site.domain}", %{domain: "denied.example"})
             |> json_response(403)
  end

  test "guest routes return a clear unsupported response", %{conn: conn, key: key} do
    api = bearer(conn, key.key)
    expected = %{"error" => "Guest provisioning is not implemented in this build."}

    assert api |> get("#{@sites}/guests") |> json_response(501) == expected
    assert api |> put("#{@sites}/guests") |> json_response(501) == expected
  end

  test "all endpoints share the core hourly rate limit", %{conn: conn, team: team, key: key} do
    team |> Ecto.Changeset.change(hourly_api_request_limit: 1) |> Repo.update!()
    conn = bearer(conn, key.key)
    assert %{"sites" => []} = conn |> get(@sites) |> json_response(200)

    assert %{"error" => _} =
             conn |> post(@sites, %{domain: "limited.example"}) |> json_response(429)
  end

  defp bearer(conn, key), do: put_req_header(conn, "authorization", "Bearer #{key}")
end

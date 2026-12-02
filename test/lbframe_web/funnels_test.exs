defmodule LbframeWeb.FunnelsTest do
  use PlausibleWeb.ConnCase, async: true

  alias Lbframe.Funnels

  @moduletag :ce_build_only

  setup %{conn: conn} do
    owner = new_user()
    site = new_site(owner: owner, domain: "funnel.example")
    start = insert(:goal, site: site, event_name: "Start")
    finish = insert(:goal, site: site, event_name: "Finish")
    {:ok, conn: browser} = log_in(%{conn: conn, user: owner})

    %{browser: browser, owner: owner, site: site, start: start, finish: finish}
  end

  test "renders the settings and reports a saved funnel", %{
    browser: browser,
    site: site,
    start: start,
    finish: finish
  } do
    path = Funnels.settings_path(site)
    assert browser |> get(path) |> html_response(200) =~ "Create funnel"
    attrs = %{name: "Signup", goal_ids: [start.id, finish.id, ""]}

    assert browser |> post(path, %{funnel: %{attrs | goal_ids: [start.id]}}) |> html_response(422) =~
             "Choose 2 to 8"

    assert browser |> post(path, %{funnel: attrs}) |> redirected_to() == path
    assert browser |> get(path) |> html_response(200) =~ "Signup"

    [%{id: id}] = Funnels.summaries(site)

    assert browser
           |> put("#{path}/#{id}", %{funnel: %{attrs | name: "Registration"}})
           |> redirected_to() == path

    assert browser |> get(path) |> html_response(200) =~ "Registration"

    report_path = "/api/stats/#{site.domain}/lbframe-funnels/#{id}"

    for params <- [
          %{period: "unsupported"},
          %{period: ["day"]},
          %{period: "day", date: "2026-02-30"},
          %{period: "realtime", date: ["2026-03-10"]},
          %{period: "day", from: "invalid"},
          %{period: "custom", from: "invalid", to: "2026-03-10"},
          %{period: "custom", from: "2026-03-11", to: "2026-03-10"},
          %{period: "custom", from: "2026-03-10"}
        ] do
      assert %{"error" => "Invalid date range."} =
               browser |> get(report_path, params) |> json_response(400)
    end

    assert %{
             "steps" => [
               %{"name" => "Start", "visitors" => 0},
               %{"name" => "Finish", "visitors" => 0}
             ]
           } =
             browser |> get(report_path, %{period: "day"}) |> json_response(200)

    assert browser |> delete("#{path}/#{id}") |> redirected_to() == path
    assert %{"error" => _} = browser |> get(report_path) |> json_response(404)
  end

  test "protects private reports and restricts editing", %{
    conn: conn,
    browser: browser,
    site: site,
    start: start,
    finish: finish
  } do
    assert {:ok, funnel} =
             Funnels.create(site, %{"name" => "Signup", "goal_ids" => [start.id, finish.id]})

    report_path = "/api/stats/#{site.domain}/lbframe-funnels/#{funnel.id}"
    assert response(conn |> get(Funnels.settings_path(site)), 302)
    assert response(conn |> get(report_path), 404)

    visitor = new_user()
    add_member(site.team, user: visitor, role: :viewer)
    {:ok, conn: viewer} = log_in(%{conn: conn, user: visitor})
    assert response(viewer |> get(Funnels.settings_path(site)), 404)
    assert %{"steps" => [_, _]} = viewer |> get(report_path) |> json_response(200)

    assert browser |> get(Funnels.settings_path(site)) |> html_response(200) =~
             "https://github.com/lbframe/plausible-ce"
  end
end

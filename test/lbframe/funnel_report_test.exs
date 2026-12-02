defmodule Lbframe.FunnelReportTest do
  use PlausibleWeb.ConnCase, async: true

  alias Lbframe.Funnels
  alias Lbframe.Funnels.Report
  alias Plausible.Stats.Query

  @moduletag :ce_build_only

  test "counts ordered, repeated and partial journeys once per visitor within the selected dates" do
    site = insert(:site)
    other_site = insert(:site)
    start = insert(:goal, site: site, page_path: "/pricing/*")
    trial = insert(:goal, site: site, event_name: "Trial", custom_props: %{"plan" => "pro"})
    buy = insert(:goal, site: site, event_name: "Buy")

    {:ok, funnel} =
      Funnels.create(site, %{"name" => "Checkout", "goal_ids" => [start.id, trial.id, buy.id]})

    base = ~N[2026-03-10 12:00:00]

    journeys = [
      {1,
       [{0, :start}, {2, :other}, {3, :trial}, {5, :buy}, {6, :buy}, {8, :start}, {9, :trial}]},
      {2, [{0, :trial}, {2, :start}, {6, :buy}]},
      {3, [{0, :start}, {1, :start}, {2, :trial}]},
      {4, [{0, :start}, {2, :wrong_trial}, {3, :buy}]},
      {5, [{0, :start}, {2, :trial}, {86_401, :buy}]},
      {6, [{0, :start}, {0, :trial}, {1, :buy}]},
      {7, [{-43_201, :start}, {1, :trial}, {2, :buy}]},
      {8, [{1, :trial}]},
      {9, [{0, :start}, {1, :trial}, {129_601, :buy}]},
      {10, [{0, :start}, {1, :trial}]}
    ]

    populate_stats(
      site,
      for {user_id, journey} <- journeys, {offset, event} <- journey do
        build_event(user_id, base, offset, event)
      end
    )

    populate_stats(other_site, [build_event(10, base, 2, :buy)])

    query =
      Query.from(site, %{"period" => "custom", "from" => "2026-03-10", "to" => "2026-03-11"})

    assert %{
             steps: [
               %{visitors: 8, conversion_from_start: 100.0, drop_off: 0},
               %{
                 visitors: 6,
                 conversion_from_start: 75.0,
                 conversion_from_previous: 75.0,
                 drop_off: 2
               },
               %{
                 visitors: 2,
                 conversion_from_start: 25.0,
                 conversion_from_previous: 33.3,
                 drop_off: 4,
                 drop_off_percentage: 66.7
               }
             ]
           } = Report.run(site, query, funnel)

    assert {:ok, repeated} =
             Funnels.create(site, %{"name" => "Return", "goal_ids" => [start.id, start.id]})

    assert %{steps: [%{visitors: 8}, %{visitors: 2}]} = Report.run(site, query, repeated)

    empty = Query.from(site, %{"period" => "day", "date" => "2026-02-01"})

    assert %{steps: [%{visitors: 0, conversion_from_start: nil} | _]} =
             Report.run(site, empty, funnel)
  end

  test "counts distinct steps in the same second and rejects earlier finishing events" do
    site = insert(:site)
    start = insert(:goal, site: site, page_path: "/pricing/*")
    finish = insert(:goal, site: site, event_name: "Buy")
    funnel = create_funnel(site, [start, finish])
    base = ~N[2026-03-10 12:00:00]

    populate_stats(site, [
      build_event(1, base, 0, :start),
      build_event(1, base, 0, :buy),
      build_event(2, base, 0, :start),
      build_event(2, base, -1, :buy)
    ])

    assert visitors(site, funnel) == [2, 1]
  end

  test "includes 24 hours exactly and excludes a finish one second later" do
    site = insert(:site)
    start = insert(:goal, site: site, page_path: "/pricing/*")
    finish = insert(:goal, site: site, event_name: "Buy")
    funnel = create_funnel(site, [start, finish])
    base = ~N[2026-03-10 12:00:00]

    # Fixed identities isolate the query window from daily salt rotation.
    populate_stats(site, [
      build_event(1, base, 0, :start),
      build_event(1, base, 86_400, :buy),
      build_event(2, base, 0, :start),
      build_event(2, base, 86_401, :buy)
    ])

    assert visitors(site, funnel) == [2, 1]
  end

  test "requires separate events for overlapping and repeated goals, even within one second" do
    site = insert(:site)
    broad = insert(:goal, site: site, page_path: "/pricing/*")
    narrow = insert(:goal, site: site, page_path: "/pricing/team")
    overlapping = create_funnel(site, [broad, narrow])
    repeated = create_funnel(site, [broad, broad], "Repeat")
    base = ~N[2026-03-10 12:00:00]
    broad_only = build(:pageview, user_id: 2, timestamp: base, pathname: "/pricing/other")

    populate_stats(site, [
      build_event(1, base, 0, :start),
      build_event(2, base, 0, :start),
      broad_only
    ])

    assert visitors(site, overlapping) == [2, 1]
    assert visitors(site, repeated) == [2, 1]
  end

  defp create_funnel(site, goals, name \\ "Journey") do
    {:ok, funnel} =
      Funnels.create(site, %{
        "name" => name,
        "goal_ids" => Enum.map(goals, & &1.id)
      })

    funnel
  end

  defp visitors(site, funnel) do
    query =
      Query.from(site, %{"period" => "custom", "from" => "2026-03-10", "to" => "2026-03-11"})

    Enum.map(Report.run(site, query, funnel).steps, & &1.visitors)
  end

  defp build_event(user_id, base, offset, event) do
    attrs = %{user_id: user_id, timestamp: NaiveDateTime.add(base, offset)}

    case event do
      :start ->
        build(:pageview, Map.put(attrs, :pathname, "/pricing/team"))

      :trial ->
        build(
          :event,
          Map.merge(attrs, %{name: "Trial", "meta.key": ["plan"], "meta.value": ["pro"]})
        )

      :wrong_trial ->
        build(
          :event,
          Map.merge(attrs, %{name: "Trial", "meta.key": ["plan"], "meta.value": ["basic"]})
        )

      :buy ->
        build(:event, Map.put(attrs, :name, "Buy"))

      :other ->
        build(:pageview, Map.put(attrs, :pathname, "/help"))
    end
  end
end

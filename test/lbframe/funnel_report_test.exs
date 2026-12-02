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
                 visitors: 5,
                 conversion_from_start: 62.5,
                 conversion_from_previous: 62.5,
                 drop_off: 3
               },
               %{
                 visitors: 1,
                 conversion_from_start: 12.5,
                 conversion_from_previous: 20.0,
                 drop_off: 4,
                 drop_off_percentage: 80.0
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

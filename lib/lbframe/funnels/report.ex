defmodule Lbframe.Funnels.Report do
  @moduledoc false

  import Ecto.Query

  alias Plausible.{ClickhouseEventV2, ClickhouseRepo, Goal}
  alias Plausible.Stats.{Goals, Time}

  def run(site, query, funnel) do
    {first, last} = Time.utc_boundaries(query)
    first = unix_second(first)
    last = unix_second(last)

    conditions = Enum.map(funnel.steps, &Goals.goal_condition(&1.goal))

    matching =
      Enum.reduce(conditions, false, fn condition, acc ->
        dynamic([e], ^condition or ^acc)
      end)

    flags = conditions ++ List.duplicate(false, 8 - length(conditions))
    [s1, s2, s3, s4, s5, s6, s7, s8] = flags

    step_flags =
      dynamic([e], fragment("[?, ?, ?, ?, ?, ?, ?, ?]", ^s1, ^s2, ^s3, ^s4, ^s5, ^s6, ^s7, ^s8))

    # ClickHouse aggregates the highest step per visitor before counting visitors
    # by depth. The only matches retained in the aggregation are goal events.
    step_events =
      from(e in ClickhouseEventV2,
        where: e.site_id == ^site.id,
        where:
          e.timestamp >= fragment("toDateTime(?, 'UTC')", ^first) and
            e.timestamp <= fragment("toDateTime(?, 'UTC')", ^last),
        where: ^matching,
        select: %{user_id: e.user_id, timestamp: e.timestamp},
        select_merge: ^%{flags: step_flags}
      )

    visitor_depth =
      from(e in subquery(step_events),
        group_by: e.user_id,
        select: %{
          depth:
            fragment(
              """
              windowFunnel(86400, 'strict_increase', 'strict_once')(toUInt64(toUnixTimestamp(?)),
                ?[1], ?[2], ?[3], ?[4], ?[5], ?[6], ?[7], ?[8])
              """,
              e.timestamp,
              e.flags,
              e.flags,
              e.flags,
              e.flags,
              e.flags,
              e.flags,
              e.flags,
              e.flags
            )
        }
      )

    depths =
      ClickhouseRepo.all(
        from(v in subquery(visitor_depth),
          group_by: v.depth,
          select: {v.depth, count()}
        )
      )
      |> Map.new()

    counts = for index <- 1..length(conditions), do: count_reaching(depths, index)
    [first_count | _] = counts

    {steps, _} =
      funnel.steps
      |> Enum.zip(counts)
      |> Enum.map_reduce(first_count, fn {step, visitors}, previous ->
        result = %{
          name: Goal.display_name(step.goal),
          visitors: visitors,
          conversion_from_start: percentage(visitors, first_count),
          conversion_from_previous: percentage(visitors, previous),
          drop_off: previous - visitors,
          drop_off_percentage: percentage(previous - visitors, previous)
        }

        {result, visitors}
      end)

    %{steps: steps}
  end

  defp unix_second(timestamp) do
    timestamp |> DateTime.from_naive!("Etc/UTC") |> DateTime.to_unix()
  end

  defp count_reaching(depths, step) do
    Enum.reduce(depths, 0, fn {depth, count}, total ->
      if depth >= step, do: total + count, else: total
    end)
  end

  defp percentage(_part, 0), do: nil
  defp percentage(part, total), do: Float.round(100.0 * part / total, 1)
end

defmodule LbframeWeb.FunnelStatsController do
  use PlausibleWeb, :controller

  alias Lbframe.Funnels
  alias Lbframe.Funnels.Report
  alias Plausible.Stats.Query
  alias PlausibleWeb.Api.Helpers, as: API

  @periods ~w(realtime 30m day month 7d 28d 30d 91d 6mo 12mo year all custom)

  def show(%{assigns: %{shared_link: %{segment_id: id}}} = conn, _params) when not is_nil(id) do
    API.not_enough_permissions(
      conn,
      "Funnels are unavailable on segment-restricted shared links."
    )
  end

  def show(conn, %{"id" => id} = params) do
    site = conn.assigns.site

    with {:ok, date_params} <- date_params(params),
         %Funnels.Definition{} = funnel <- Funnels.get(site, id) do
      query = Query.from(site, date_params)
      json(conn, Report.run(site, query, funnel))
    else
      nil -> API.not_found(conn, "Funnel not found.")
      :error -> API.bad_request(conn, "Invalid date range.")
    end
  end

  defp date_params(params) do
    period = Map.get(params, "period", "30d")

    with true <- period in @periods,
         {:ok, _date} <- optional_date(params, "date"),
         {:ok, first} <- optional_date(params, "from"),
         {:ok, last} <- optional_date(params, "to") do
      date_params_for_period(period, params, first, last)
    else
      _ -> :error
    end
  end

  defp date_params_for_period("custom", params, %Date{} = first, %Date{} = last) do
    if Date.after?(first, last) do
      :error
    else
      {:ok, Map.take(params, ["period", "from", "to"])}
    end
  end

  defp date_params_for_period("custom", _params, _first, _last), do: :error
  defp date_params_for_period("realtime", _params, _first, _last), do: {:ok, %{"period" => "30m"}}

  defp date_params_for_period(period, params, _first, _last) do
    {:ok, params |> Map.take(["date"]) |> Map.put("period", period)}
  end

  defp optional_date(params, key) do
    case Map.fetch(params, key) do
      {:ok, date} when is_binary(date) -> Date.from_iso8601(date)
      {:ok, _} -> :error
      :error -> {:ok, nil}
    end
  end
end

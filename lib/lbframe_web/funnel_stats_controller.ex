defmodule LbframeWeb.FunnelStatsController do
  use PlausibleWeb, :controller

  alias Lbframe.Funnels
  alias Lbframe.Funnels.Report
  alias Plausible.Stats.Query
  alias PlausibleWeb.Api.Helpers, as: API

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

  defp date_params(%{"period" => "custom", "from" => from, "to" => to})
       when is_binary(from) and is_binary(to) do
    with {:ok, first} <- Date.from_iso8601(from),
         {:ok, last} <- Date.from_iso8601(to),
         comparison when comparison in [:lt, :eq] <- Date.compare(first, last) do
      {:ok, %{"period" => "custom", "from" => from, "to" => to}}
    else
      _ -> :error
    end
  end

  defp date_params(%{"period" => "custom"}), do: :error
  defp date_params(%{"period" => "realtime"}), do: {:ok, %{"period" => "30m"}}

  defp date_params(params) do
    case Map.fetch(params, "date") do
      :error ->
        {:ok, Map.take(params, ["period"])}

      {:ok, date} when is_binary(date) ->
        case Date.from_iso8601(date) do
          {:ok, _} -> {:ok, Map.take(params, ["period", "date"])}
          _ -> :error
        end

      _ ->
        :error
    end
  end
end

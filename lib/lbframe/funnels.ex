defmodule Lbframe.Funnels do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Changeset
  alias Lbframe.Funnels.{Definition, Step}
  alias Plausible.{Goal, Repo}

  @max_id 9_223_372_036_854_775_807
  @step_count 2..8

  def list(site) do
    Repo.all(from(d in for_site(site), order_by: [asc: d.name], preload: [steps: :goal]))
  end

  def summaries(site) do
    Repo.all(
      from(d in for_site(site),
        join: s in assoc(d, :steps),
        group_by: d.id,
        order_by: [asc: d.name],
        select: %{id: d.id, name: d.name, steps_count: count(s.id)}
      )
    )
  end

  def get(site, id) do
    case parse_id(id) do
      {:ok, id} ->
        for_site(site)
        |> where([d], d.id == ^id)
        |> join(:inner, [d], s in assoc(d, :steps))
        |> join(:inner, [_d, s], g in assoc(s, :goal))
        |> order_by([_d, s], asc: s.position)
        |> preload([_d, s, g], steps: {s, goal: g})
        |> Repo.one()

      :error ->
        nil
    end
  end

  def create(site, attrs) do
    Repo.transact(fn ->
      with {:ok, _site} <- lock_site(site) do
        %Definition{site_id: site.id}
        |> Definition.changeset(attrs)
        |> save(site, attrs["goal_ids"], &Repo.insert/1)
      end
    end)
  end

  def update(site, id, attrs) do
    Repo.transact(fn ->
      with {:ok, _site} <- lock_site(site),
           {:ok, definition} <- lock_definition(site, id) do
        definition
        |> Definition.changeset(attrs)
        |> save(site, attrs["goal_ids"], &Repo.update/1)
      end
    end)
  end

  def delete(site, id) do
    Repo.transact(fn ->
      with {:ok, _site} <- lock_site(site),
           {:ok, definition} <- lock_definition(site, id) do
        Repo.delete(definition)
      end
    end)
  end

  def settings_path(site) do
    "/" <> URI.encode(site.domain, &URI.char_unreserved?/1) <> "/settings/funnels"
  end

  defp for_site(site), do: from(d in Definition, where: d.site_id == ^site.id)

  defp lock_site(site) do
    case Repo.one(
           from(s in Plausible.Site, where: s.id == ^site.id, select: s.id, lock: "FOR UPDATE")
         ) do
      nil -> {:error, :not_found}
      id -> {:ok, id}
    end
  end

  defp lock_definition(site, id) do
    with {:ok, id} <- parse_id(id),
         %Definition{} = definition <-
           Repo.one(from(d in for_site(site), where: d.id == ^id, lock: "FOR UPDATE")) do
      {:ok, definition}
    else
      _ -> {:error, :not_found}
    end
  end

  defp save(changeset, _site, _ids, _persist) when not changeset.valid?,
    do: {:error, changeset}

  defp save(changeset, site, raw_ids, persist) do
    with {:ok, goal_ids} <- validate_goals(site, raw_ids),
         {:ok, definition} <- persist.(changeset) do
      Repo.delete_all(from(s in Step, where: s.funnel_id == ^definition.id))

      steps =
        Enum.with_index(goal_ids, 1)
        |> Enum.map(fn {id, position} ->
          %{funnel_id: definition.id, goal_id: id, position: position}
        end)

      Repo.insert_all(Step, steps)
      {:ok, Repo.preload(definition, steps: :goal)}
    else
      {:error, :invalid_goals} ->
        {:error, Changeset.add_error(changeset, :goal_ids, "Choose 2 to 8 goals from this site")}

      error ->
        error
    end
  end

  defp validate_goals(site, ids) when is_list(ids) and length(ids) in @step_count do
    parsed = Enum.map(ids, &parse_id/1)

    if Enum.all?(parsed, &match?({:ok, _}, &1)) do
      goal_ids = Enum.map(parsed, fn {:ok, id} -> id end)
      unique_ids = Enum.uniq(goal_ids)

      found =
        Repo.all(
          from(g in Goal,
            where: g.site_id == ^site.id and g.id in ^unique_ids,
            select: g.id,
            order_by: g.id,
            lock: "FOR KEY SHARE"
          )
        )

      if length(found) == length(unique_ids),
        do: {:ok, goal_ids},
        else: {:error, :invalid_goals}
    else
      {:error, :invalid_goals}
    end
  end

  defp validate_goals(_site, _ids), do: {:error, :invalid_goals}

  defp parse_id(id) when is_integer(id) and id > 0 and id <= @max_id, do: {:ok, id}

  defp parse_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {id, ""} -> parse_id(id)
      _ -> :error
    end
  end

  defp parse_id(_), do: :error
end

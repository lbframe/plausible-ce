defmodule Lbframe.FunnelsTest do
  use PlausibleWeb.ConnCase, async: true

  alias Lbframe.Funnels
  alias Plausible.Goals

  @moduletag :ce_build_only

  setup do
    site = insert(:site)
    start = insert(:goal, site: site, event_name: "Start")
    finish = insert(:goal, site: site, event_name: "Finish")
    %{site: site, start: start, finish: finish}
  end

  test "creates, renames, reorders and deletes a funnel", %{
    site: site,
    start: start,
    finish: finish
  } do
    assert {:ok, funnel} =
             Funnels.create(site, %{"name" => " Checkout ", "goal_ids" => [start.id, finish.id]})

    assert funnel.name == "Checkout"
    assert Enum.map(funnel.steps, & &1.goal_id) == [start.id, finish.id]

    assert {:ok, updated} =
             Funnels.update(site, funnel.id, %{
               "name" => "Purchase",
               "goal_ids" => [finish.id, start.id, start.id]
             })

    assert updated.name == "Purchase"
    assert Enum.map(updated.steps, & &1.goal_id) == [finish.id, start.id, start.id]
    assert [%{id: id, name: "Purchase", steps_count: 3}] = Funnels.summaries(site)
    assert id == funnel.id
    assert {:ok, _deleted} = Funnels.delete(site, funnel.id)
    assert [] == Funnels.list(site)
  end

  test "validates the name, length, goal ownership and site scoping", %{
    site: site,
    start: start,
    finish: finish
  } do
    other = insert(:site)
    foreign = insert(:goal, site: other, event_name: "Foreign")
    attrs = %{"name" => "Signup", "goal_ids" => [start.id, finish.id]}

    for invalid_ids <- [
          [start.id],
          List.duplicate(start.id, 9),
          [start.id, foreign.id],
          [start.id, "invalid"]
        ] do
      assert {:error, changeset} = Funnels.create(site, %{attrs | "goal_ids" => invalid_ids})
      assert changeset.errors[:goal_ids]
    end

    assert {:error, changeset} = Funnels.create(site, %{attrs | "name" => " "})
    assert changeset.errors[:name]
    assert {:ok, funnel} = Funnels.create(site, attrs)
    assert {:error, changeset} = Funnels.create(site, attrs)
    assert changeset.errors[:name]
    assert nil == Funnels.get(other, funnel.id)
    assert {:error, :not_found} = Funnels.update(other, funnel.id, attrs)
    assert {:error, :not_found} = Funnels.delete(other, funnel.id)
  end

  test "removes affected definitions when a goal or site is deleted", %{
    site: site,
    start: start,
    finish: finish
  } do
    attrs = %{"name" => "Signup", "goal_ids" => [start.id, finish.id, start.id]}
    assert {:ok, funnel} = Funnels.create(site, attrs)
    assert :ok = Goals.delete(start.id, site)
    assert nil == Funnels.get(site, funnel.id)

    assert {:ok, remaining} =
             Funnels.create(site, %{attrs | "goal_ids" => [finish.id, finish.id]})

    Plausible.Repo.delete!(site)
    assert nil == Funnels.get(site, remaining.id)
  end
end

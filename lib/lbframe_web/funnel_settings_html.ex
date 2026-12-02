defmodule LbframeWeb.FunnelSettingsHTML do
  use PlausibleWeb, :component

  def index(assigns) do
    ~H"""
    <section class="space-y-5">
      <h3 class="text-xl font-semibold">Funnels</h3>

      <p :if={@goals == []}>
        To create a funnel,
        <.styled_link href={String.replace_suffix(@path, "/funnels", "/goals")}>
          set up a goal
        </.styled_link>
        first.
      </p>

      <p :if={@goals != []} class="text-sm text-gray-500 dark:text-gray-400">
        Editing a goal updates every funnel that uses it.
      </p>

      <div :if={@goals != []} class="rounded-md bg-white p-5 dark:bg-gray-900">
        <h4 class="mb-4 text-lg font-semibold">New funnel</h4>
        <.funnel_form
          action={@path}
          method="post"
          goals={@goals}
          invalid={invalid_for(@invalid, :new)}
        />
      </div>

      <details
        :for={funnel <- @definitions}
        class="rounded-md bg-white p-5 dark:bg-gray-900"
        open={invalid_for(@invalid, to_string(funnel.id)) != nil}
      >
        <summary class="cursor-pointer font-semibold">
          {funnel.name} <span class="font-normal">({length(funnel.steps)} steps)</span>
        </summary>
        <div class="mt-4">
          <.funnel_form
            action={"#{@path}/#{funnel.id}"}
            method="put"
            goals={@goals}
            funnel={funnel}
            invalid={invalid_for(@invalid, to_string(funnel.id))}
          />
          <.form for={%{}} action={"#{@path}/#{funnel.id}"} method="delete" class="mt-4">
            <.button type="submit" theme="danger" data-confirm={"Delete #{funnel.name}?"}>
              Delete funnel
            </.button>
          </.form>
        </div>
      </details>
    </section>
    """
  end

  attr(:action, :string, required: true)
  attr(:method, :string, required: true)
  attr(:goals, :list, required: true)
  attr(:invalid, :map, default: nil)
  attr(:funnel, :map, default: nil)

  defp funnel_form(assigns) do
    name = if assigns.funnel, do: assigns.funnel.name, else: ""
    goal_ids = if assigns.funnel, do: Enum.map(assigns.funnel.steps, & &1.goal_id), else: []

    attrs = if assigns.invalid, do: assigns.invalid.attrs, else: %{}

    assigns =
      assign(assigns,
        name: Map.get(attrs, "name", name),
        goal_ids: Map.get(attrs, "goal_ids", goal_ids)
      )

    ~H"""
    <.form for={%{}} action={@action} method={@method} class="space-y-3">
      <div :if={@invalid} role="alert" class="text-sm text-red-600 dark:text-red-400">
        <p :for={error <- @invalid.errors}>{error}</p>
      </div>
      <label class="block text-sm font-medium">
        Funnel name
        <input
          class="mt-1 block w-full rounded-md border-gray-300 dark:border-gray-600 dark:bg-gray-800"
          type="text"
          name="funnel[name]"
          maxlength="100"
          required
          value={@name}
        />
      </label>
      <p class="text-sm text-gray-500 dark:text-gray-400">
        Choose 2 to 8 goals in the order visitors should complete them.
      </p>
      <div class="grid gap-3 sm:grid-cols-2">
        <label :for={position <- 1..8} class="block text-sm font-medium">
          Step {position}
          <select
            name="funnel[goal_ids][]"
            required={position <= 2}
            class="mt-1 block w-full rounded-md border-gray-300 dark:border-gray-600 dark:bg-gray-800"
          >
            <option value="">{if position <= 2, do: "Choose a goal", else: "Optional"}</option>
            <option
              :for={goal <- @goals}
              value={goal.id}
              selected={to_string(goal.id) == to_string(Enum.at(@goal_ids, position - 1))}
            >
              {Plausible.Goal.display_name(goal)}
            </option>
          </select>
        </label>
      </div>
      <.button type="submit">{if @funnel, do: "Save changes", else: "Create funnel"}</.button>
    </.form>
    """
  end

  defp invalid_for(%{form: form} = invalid, form), do: invalid
  defp invalid_for(_, _), do: nil
end

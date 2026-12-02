defmodule Lbframe.Funnels.Step do
  @moduledoc false

  use Ecto.Schema

  schema "lbframe_funnel_steps" do
    belongs_to(:funnel, Lbframe.Funnels.Definition)
    belongs_to(:goal, Plausible.Goal)
    field(:position, :integer)
  end
end

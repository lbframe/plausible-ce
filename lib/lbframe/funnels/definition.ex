defmodule Lbframe.Funnels.Definition do
  @moduledoc false

  use Ecto.Schema
  import Ecto.Changeset

  schema "lbframe_funnels" do
    belongs_to(:site, Plausible.Site)
    field(:name, :string)

    has_many(:steps, Lbframe.Funnels.Step,
      foreign_key: :funnel_id,
      preload_order: [asc: :position]
    )

    timestamps()
  end

  def changeset(definition, params) do
    definition
    |> cast(params, [:name])
    |> update_change(:name, &String.trim/1)
    |> validate_required(:name)
    |> validate_length(:name, max: 100)
    |> unique_constraint([:site_id, :name], error_key: :name)
  end
end

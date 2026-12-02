defmodule Plausible.Repo.Migrations.CreateLbframeFunnels do
  use Ecto.Migration

  def change do
    create table(:lbframe_funnels) do
      add(:site_id, references(:sites, on_delete: :delete_all), null: false)
      add(:name, :string, null: false)

      timestamps()
    end

    create(unique_index(:lbframe_funnels, [:site_id, :name]))

    create table(:lbframe_funnel_steps) do
      add(:funnel_id, references(:lbframe_funnels, on_delete: :delete_all), null: false)
      add(:goal_id, references(:goals, on_delete: :nilify_all))
      add(:position, :integer, null: false)
    end

    create(unique_index(:lbframe_funnel_steps, [:funnel_id, :position]))
    create(index(:lbframe_funnel_steps, [:goal_id]))

    create(
      constraint(:lbframe_funnel_steps, :lbframe_step_position, check: "position BETWEEN 1 AND 8")
    )

    # Goal deletion removes the complete definition so its meaning cannot silently
    # change. Explicitly replacing steps during a funnel update does not fire this.
    execute(
      """
      CREATE FUNCTION lbframe_remove_funnel_with_deleted_goal() RETURNS trigger
      LANGUAGE plpgsql AS $$
      BEGIN
        DELETE FROM lbframe_funnels WHERE id = NEW.funnel_id;
        RETURN NULL;
      END;
      $$
      """,
      "DROP FUNCTION lbframe_remove_funnel_with_deleted_goal()"
    )

    execute(
      """
      CREATE TRIGGER lbframe_funnel_goal_deleted
      AFTER UPDATE OF goal_id ON lbframe_funnel_steps
      FOR EACH ROW WHEN (OLD.goal_id IS NOT NULL AND NEW.goal_id IS NULL)
      EXECUTE FUNCTION lbframe_remove_funnel_with_deleted_goal()
      """,
      "DROP TRIGGER lbframe_funnel_goal_deleted ON lbframe_funnel_steps"
    )
  end
end

# LB FRAME changes to Plausible CE v3.2.2

The independent implementation lives under `lib/lbframe/`,
`lib/lbframe_web/`, and `assets/js/dashboard/lbframe/`.

| Core file | Integration point |
| --- | --- |
| `lib/plausible/auth/auth.ex` | Bind Sites API keys to an eligible CE team while preserving core key storage and hashing. |
| `lib/plausible_web/controllers/settings_controller.ex` | Apply the CE team-role check to Sites API key settings. |
| `lib/plausible_web/controllers/stats_controller.ex` | Mount the site's CE funnel definitions in the dashboard data. |
| `lib/plausible_web/plugs/authorize_public_api.ex` | Share core Bearer authentication, scope checks and rate limiting with the independent Sites API. |
| `lib/plausible_web/router.ex` | Route CE provisioning, funnel settings and funnel reporting. |
| `lib/plausible_web/views/layout_view.ex` | Show the Funnels tab for CE sites. |
| `lib/plausible_web/templates/settings/new_api_key.html.heex` | Show the Sites API key selector in CE. |
| `lib/plausible_web/templates/stats/stats.html.heex` | Expose CE funnel availability to the dashboard. |
| `assets/css/app.css` | Include CE funnel settings in Tailwind source scanning. |
| `assets/js/dashboard/stats/behaviours/index.js` | Mount the CE report in the existing dashboard tab. |
| `lib/plausible_web/templates/layout/_footer.html.heex` | Link to the corresponding source from the CE footer. |
| `lib/plausible_web/templates/layout/app.html.heex` | Show a compact source footer on views that hide the main footer. |
| `Dockerfile` | Build from CE sources with Alpine's LTS Node package. |
| `.github/workflows/build-public-images-ghcr.yml` | Build and smoke-test CE releases before publishing LB FRAME tags on a GitHub-hosted amd64 runner. |
| `.github/workflows/elixir.yml` | Run CE tests with Postgres and ClickHouse on GitHub-hosted runners and disable inherited EE jobs for the fork. |
| `.github/workflows/node.yml` | Run frontend checks on GitHub-hosted runners for the fork. |
| `.github/workflows/codespell.yml` | Run spelling checks on source directories present in the fork. |
| `.github/workflows/migrations-validation.yml` | Use the release smoke test for the fork's additive migration. |
| `config/.env.test` | Restore synthetic OAuth fixture inputs used by the core Google API tests. |
| `test/plausible_web/controllers/settings_controller_test.exs` | Keep the cloud subscription-gate assertion scoped to the cloud build. |
| `test/plausible_web/controllers/site_controller_test.exs` | Expect the CE Funnels settings link. |
| `test/plausible_web/controllers/stats_controller_test.exs` | Normalize checkout line endings in expected export fixtures. |

## Operations

- Run the normal release migrations before starting the new image. The
  reversible Postgres migration adds `lbframe_funnels` and
  `lbframe_funnel_steps`, with foreign keys to core sites and goals. It
  defines a trigger on the new steps table to delete a funnel if one of
  its goals is deleted. There are no core table alterations, ClickHouse
  migrations, or new environment variables.
- An image rollback can leave the additive migration in place. Rolling
  back the migration removes saved funnel definitions. Revoke Sites API
  keys separately if decommissioning this feature.
- Funnel reports use strictly increasing native event timestamps and the
  core visitor ID, with a 24-hour window and every step inside the chosen
  date range. Steps in the same recorded second cannot advance the funnel.
  Date comparisons, dashboard filters and imported aggregate data are
  ignored. Segment-restricted shared links cannot request funnel reports.
- Site-domain updates support the documented domain and tracker-script
  settings. Timezone is accepted when creating a site. Guest provisioning
  endpoints are outside this release.

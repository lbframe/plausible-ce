# LB FRAME changes to Plausible CE v3.2.2

The independent implementation lives under `lib/lbframe/`,
`lib/lbframe_web/`, and `assets/js/dashboard/lbframe/`.

| Core file | Integration point |
| --- | --- |
| `lib/plausible/auth/auth.ex` | Bind Sites API keys to an eligible CE team while preserving core key storage and hashing. |
| `lib/plausible_web/controllers/settings_controller.ex` | Apply the CE team-role check to Sites API key settings. |
| `lib/plausible_web/controllers/stats_controller.ex` | Mount the site's CE funnel definitions in the dashboard data. |
| `lib/plausible_web/plugs/authorize_public_api.ex` | Share core Bearer authentication, scope checks and rate limiting with the independent Sites API. |
| `lib/plausible_web/tracker.ex` | Handle concurrent initialization of tracker configuration without locking the site. |
| `lib/plausible_web/router.ex` | Route CE provisioning, funnel settings and funnel reporting. |
| `lib/plausible_web/views/layout_view.ex` | Show the Funnels tab for CE sites. |
| `lib/plausible_web/templates/settings/new_api_key.html.heex` | Show the Sites API key selector in CE. |
| `lib/plausible_web/templates/stats/stats.html.heex` | Expose CE funnel availability to the dashboard. |
| `assets/css/app.css` | Include CE funnel settings in Tailwind source scanning. |
| `assets/js/dashboard/stats/behaviours/index.js` | Mount the CE report in the existing dashboard tab. |
| `lib/plausible_web/templates/layout/_footer.html.heex` | Link to the corresponding source from the CE footer. |
| `lib/plausible_web/templates/layout/app.html.heex` | Show a compact source footer on views that hide the main footer. |
| `Dockerfile` | Build from CE sources with a pinned Alpine LTS Node package and embed the build ref in the image. |
| `.github/workflows/build-public-images-ghcr.yml` | Build and smoke-test CE releases before publishing LB FRAME tags on a GitHub-hosted amd64 runner. |
| `.github/workflows/elixir.yml` | Run CE tests with Postgres and ClickHouse, plus formatting, Credo and Dialyzer, on GitHub-hosted runners. |
| `.github/workflows/node.yml` | Run frontend checks on GitHub-hosted runners for the fork. |
| `.github/workflows/codespell.yml` | Run spelling checks on source directories present in the fork. |
| `.github/workflows/migrations-validation.yml` | Use the release smoke test for the fork's additive migration. |
| `.dialyzer_ignore_ce.exs` | Baseline the existing CE warnings by file, line and warning type so CI still rejects new findings. |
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
  migrations, or new deployment configuration.
- An image rollback can leave the additive migration in place. Rolling
  back the migration removes saved funnel definitions. Revoke Sites API
  keys separately if decommissioning this feature.
- Funnel reports use core visitor IDs and an inclusive 24-hour
  ClickHouse `windowFunnel` window, with every step inside the chosen date
  range. Steps advance in funnel order with non-decreasing timestamps.
  ClickHouse orders ties by step because the native event timestamps only
  preserve seconds. The `strict_once` mode requires a distinct event row for
  each completed step, including repeated or overlapping goals.
- Plausible's daily salt rotation resets visitor identity, ending journeys
  that span a rotation. Date comparisons, dashboard filters and imported
  aggregate data are ignored. Segment-restricted shared links cannot request
  funnel reports. Editing a goal updates all funnels that reference it.
- Site-domain updates support the documented domain and tracker-script
  settings. Timezone is accepted when creating a site. GET and PUT guest
  requests return HTTP 501. Billing team members can create API keys and
  use read endpoints, consistent with the documented Stats API roles.
- The full footer and compact footer on embedded dashboards link to the
  running tag or commit through `BUILD_REF`. Local builds with no ref link
  to the repository root.

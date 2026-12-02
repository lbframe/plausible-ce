# Existing warnings from the imported CE build with enterprise branches disabled.
[
  ~r|^lib/plausible/teams\.ex:171:pattern_match_cov |,
  ~r|^lib/plausible/teams\.ex:407:24:exact_eq |,
  ~r|^lib/plausible/teams/invitations\.ex:255:24:exact_eq |,
  ~r|^lib/plausible/teams/memberships\.ex:74:7:pattern_match |,
  ~r|^lib/plausible/teams/memberships/leave\.ex:40:24:exact_eq |,
  ~r|^lib/plausible/teams/memberships/remove\.ex:41:24:exact_eq |,
  ~r|^lib/plausible_web/controllers/site/membership_controller\.ex:191:26:pattern_match |,
  ~r|^lib/plausible_web/controllers/site/membership_controller\.ex:199:36:pattern_match |,
  ~r|^lib/plausible_web/controllers/stats_controller\.ex:77:93:guard_fail |,
  ~r|^lib/plausible_web/live/goal_settings/form\.ex:583:10:unused_fun |,
  ~r|^lib/plausible_web/plugs/authorize_public_api\.ex:77:46:guard_fail |,
  ~r|^lib/plausible_web/plugs/authorize_public_api\.ex:259:23:guard_fail |,
  ~r|^lib/plausible_web/plugs/authorize_public_api\.ex:284:23:guard_fail |,
  ~r|^lib/plausible_web/plugs/authorize_site_access\.ex:91:56:guard_fail |,
  ~r|^lib/plausible_web/templates/settings/preferences\.html\.heex:1:pattern_match |,
  ~r|^lib/plausible_web/templates/settings/preferences\.html\.heex:20:exact_eq |,
  ~r|^lib/plausible_web/templates/settings/security\.html\.heex:1:pattern_match |,
  ~r|^lib/plausible_web/templates/settings/security\.html\.heex:35:exact_eq |,
  ~r|^lib/plausible_web/templates/settings/security\.html\.heex:122:exact_eq |,
  ~r|^lib/plausible_web/views/layout_view\.ex:1:pattern_match |
]

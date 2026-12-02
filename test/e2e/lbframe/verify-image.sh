#!/usr/bin/env bash
set -euo pipefail

image=${1:?Pass the locally built image tag}
export LBFRAME_SMOKE_BUILD_REF=${2:-}
suffix=$(openssl rand -hex 5)
network="lbframe-smoke-${suffix}"
postgres="${network}-postgres"
clickhouse="${network}-clickhouse"
app="${network}-app"

cleanup() {
  docker rm -fv "$app" "$postgres" "$clickhouse" >/dev/null 2>&1 || true
  docker network rm "$network" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker network create "$network" >/dev/null
docker run -d --name "$postgres" --network "$network" --network-alias postgres \
  -e POSTGRES_HOST_AUTH_METHOD=trust postgres:18 >/dev/null
docker run -d --name "$clickhouse" --network "$network" --network-alias clickhouse \
  -e CLICKHOUSE_SKIP_USER_SETUP=1 clickhouse/clickhouse-server:25.11.5.8-alpine >/dev/null

ready() {
  for _ in {1..60}; do
    if "$@" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  echo "Timed out waiting for $1" >&2
  return 1
}

ready docker exec "$postgres" pg_isready -U postgres -h 127.0.0.1
ready docker exec "$clickhouse" clickhouse-client --query 'SELECT 1'

export SECRET_KEY_BASE
SECRET_KEY_BASE=$(openssl rand -hex 64)
export LBFRAME_SMOKE_PASSWORD
LBFRAME_SMOKE_PASSWORD=$(openssl rand -hex 24)
export BASE_URL="http://localhost:${LBFRAME_SMOKE_PORT:-18651}"
export CLICKHOUSE_FLUSH_INTERVAL_MS=200
export DATABASE_URL CLICKHOUSE_DATABASE_URL

opts=(
  --network "$network" -e SECRET_KEY_BASE -e BASE_URL -e DATABASE_URL
  -e CLICKHOUSE_DATABASE_URL -e CLICKHOUSE_FLUSH_INTERVAL_MS
)

for scenario in fresh upgrade; do
  export LBFRAME_SMOKE_SCENARIO="$scenario"
  DATABASE_URL="postgres://postgres@postgres/lbframe_${scenario}"
  CLICKHOUSE_DATABASE_URL="http://clickhouse:8123/lbframe_${scenario}"

  docker run --rm "${opts[@]}" "$image" db createdb

  if [[ "$scenario" == upgrade ]]; then
    # In this disposable container, run only the unmodified v3.2.2 migrations.
    docker run --rm "${opts[@]}" --user 0:0 --entrypoint sh "$image" -ec '
      mv /app/lib/plausible-*/priv/repo/migrations/20261202000000_create_lbframe_funnels.exs /tmp/
      exec /entrypoint.sh db migrate
    '
    docker exec "$postgres" psql -v ON_ERROR_STOP=1 -U postgres -d lbframe_upgrade -tAc \
      "SELECT to_regclass('lbframe_funnels') IS NULL" | grep -qx t

    docker run --rm "${opts[@]}" --entrypoint /app/bin/plausible "$image" eval '
      {:ok, _} = Application.ensure_all_started(:plausible)
      owner = Plausible.Repo.insert!(%Plausible.Auth.User{
        name: "Upgrade owner", email: "upgrade-owner@example.test",
        email_verified: true, password_hash: Plausible.Auth.Password.hash("synthetic-test-owner")
      })
      {:ok, %{site: site}} = Plausible.Sites.create(owner, %{domain: "pre-upgrade.example"})
      {:ok, _} = Plausible.Goals.create(site, %{"goal_type" => "event", "event_name" => "Legacy signup"})
    '
  fi

  docker run --rm "${opts[@]}" "$image" db migrate
  if [[ "$scenario" == upgrade ]]; then
    docker exec "$postgres" psql -v ON_ERROR_STOP=1 -U postgres -d lbframe_upgrade -tAc \
      "SELECT count(*) FROM sites JOIN goals ON goals.site_id = sites.id
       WHERE sites.domain = 'pre-upgrade.example' AND goals.event_name = 'Legacy signup'" | grep -qx 1
  fi

  docker run --rm "${opts[@]}" --name "$app" -d \
    -e LBFRAME_SMOKE_PASSWORD -p "127.0.0.1:${LBFRAME_SMOKE_PORT:-18651}:8000" "$image" >/dev/null
  ready curl --fail --silent "$BASE_URL/login"
  docker exec "$app" /app/bin/plausible rpc '
    Plausible.Repo.insert!(%Plausible.Auth.User{
      name: "Smoke owner", email: "smoke-owner@example.test", email_verified: true,
      password_hash: Plausible.Auth.Password.hash(System.fetch_env!("LBFRAME_SMOKE_PASSWORD"))
    })
    :ok
  ' >/dev/null

  python3 "$(dirname "$0")/smoke.py"
  docker stop "$app" >/dev/null
done

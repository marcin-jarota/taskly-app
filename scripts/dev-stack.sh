#!/usr/bin/env bash
# Runs the whole stack (postgres, backend, frontend) in the foreground with
# names unique to this checkout, so several worktrees can run side by side on
# one Docker daemon. Ctrl+C (or stopping the process) stops the containers.
#
# Ports come from WEB_PORT / API_PORT / DB_PORT in the environment, else .env.
# With socat installed, the containers publish on ports Docker picks and this
# script listens on the requested ports itself, forwarding to them. Tools that
# find servers by the listening process (the Flyps Code Servers panel) then see
# them; ports published by Docker belong to the daemon, not to this script.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] || cp .env.example .env

COMPOSE_PROJECT_NAME="taskly-$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9_\n-' '-')"
export COMPOSE_PROJECT_NAME
export POSTGRES_VOLUME="${COMPOSE_PROJECT_NAME}_postgres-data"

if ! command -v socat >/dev/null; then
  exec docker compose up --build
fi

# The environment wins over .env, as it does in Compose.
port() {
  local value="${!1:-}"
  [ -n "$value" ] || value="$(sed -n "s/^$1=//p" .env | tail -n 1)"
  [ -n "$value" ] || { echo "$1 is not set in the environment or .env" >&2; exit 1; }
  echo "$value"
}
web_port="$(port WEB_PORT)"
api_port="$(port API_PORT)"
db_port="$(port DB_PORT)"

# Port 0: Docker picks a free loopback port for each service.
export WEB_PORT=0 API_PORT=0 DB_PORT=0

cleanup() {
  trap - EXIT INT TERM
  kill $(jobs -p) 2>/dev/null || true
  docker compose stop
  exit
}
trap cleanup EXIT INT TERM

docker compose up --build -d --wait

forward() { # <listen port> <service> <container port>
  socat "TCP-LISTEN:$1,bind=127.0.0.1,fork,reuseaddr" "TCP:$(docker compose port "$2" "$3")" &
}
forward "$web_port" frontend 80
forward "$api_port" backend 8000
forward "$db_port" postgres 5432

echo "Web http://localhost:$web_port  API http://localhost:$api_port/docs  Postgres localhost:$db_port"
# In the background, so a signal to this script runs cleanup at once.
docker compose logs -f --since 0s &
wait $!

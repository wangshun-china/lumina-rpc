#!/usr/bin/env bash

# Switch Lumina-RPC to local development infrastructure.
# The script only sets local defaults for missing variables; existing shell
# environment values always win.

if [ -z "${BASH_VERSION:-}" ]; then
  exec bash "$0" "$@"
fi

set -Eeuo pipefail

PROJECT_NAME="lumina"
PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
COMPOSE_FILE="$PROJECT_ROOT/docker-compose.yml"

log() {
  printf '\n==> %s\n' "$1"
}

die() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 1
}

ensure_env() {
  name="$1"
  default_value="$2"
  if [ -z "${!name:-}" ]; then
    export "$name=$default_value"
    printf 'Set default %s=%s\n' "$name" "$default_value"
  else
    printf 'Keep existing %s\n' "$name"
  fi
}

docker_compose() {
  if docker compose version >/dev/null 2>&1; then
    docker compose "$@"
  elif command -v docker-compose >/dev/null 2>&1; then
    docker-compose "$@"
  else
    die "Docker Compose is not available. Install docker compose plugin or docker-compose."
  fi
}

remove_container_if_exists() {
  name="$1"
  if docker container inspect "$name" >/dev/null 2>&1; then
    printf 'Removing container: %s\n' "$name"
    docker stop -t 10 "$name" >/dev/null 2>&1 || true
    docker rm -f "$name" >/dev/null 2>&1 || true
  fi
}

wait_for_container_health() {
  name="$1"
  attempts="${2:-30}"
  for i in $(seq 1 "$attempts"); do
    status="$(docker inspect -f '{{.State.Health.Status}}' "$name" 2>/dev/null || echo "missing")"
    if [ "$status" = "healthy" ]; then
      printf '%s healthy\n' "$name"
      return 0
    fi

    printf 'waiting %s... (%s/%s, status=%s)\n' "$name" "$i" "$attempts" "$status"
    sleep 2
  done

  docker ps -a --filter "name=$name" --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
  docker logs "$name" --tail 80 2>/dev/null || true
  die "$name is not healthy after waiting"
}

command -v docker >/dev/null 2>&1 || die "Docker is not installed or not in PATH."
[ -f "$COMPOSE_FILE" ] || die "Missing compose file: $COMPOSE_FILE"

log "Load local development defaults"
ensure_env LUMINA_RPC_MYSQL_ROOT_PASSWORD "lumina123"
ensure_env LUMINA_RPC_MYSQL_HOST "localhost"
ensure_env LUMINA_RPC_MYSQL_DATABASE "lumina"
ensure_env LUMINA_RPC_MYSQL_USERNAME "lumina"
ensure_env LUMINA_RPC_MYSQL_PASSWORD "lumina123"
ensure_env LUMINA_RPC_MYSQL_PORT "3306"
ensure_env LUMINA_RPC_MYSQL_POOL_SIZE "10"

log "Remove Lumina-RPC containers to free local ports"
for container in \
  lumina-mysql \
  lumina-control-plane \
  lumina-dashboard \
  lumina-sample-engine \
  lumina-sample-signal \
  lumina-sample-radar \
  lumina-sample-command
do
  remove_container_if_exists "$container"
done

log "Start Lumina-RPC local MySQL"
cd "$PROJECT_ROOT"
docker_compose -f "$COMPOSE_FILE" up -d mysql

log "Wait for Lumina-RPC MySQL"
wait_for_container_health "lumina-mysql" 30

log "Running Lumina-RPC containers"
docker ps --filter "name=$PROJECT_NAME" --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'

cat <<'EOF'

Local development middleware is up.

Typical next steps:
  - Control plane: run lumina-control-plane from IDE or Maven
  - Dashboard: cd lumina-dashboard && pnpm dev
  - MySQL: localhost:3306

EOF

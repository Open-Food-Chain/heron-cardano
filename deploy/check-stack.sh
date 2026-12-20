#!/usr/bin/env bash
# check-stack.sh: checks one Heron stack's container states with docker compose ps only and fails if a service is not running.
set -euo pipefail
umask 077

TARGET=${1:-}
REPO_DIR=$HOME/ofc/heron-cardano
ENV_DIR=$HOME/ofc-env

case $TARGET in
  staging)
    env_file=$ENV_DIR/heron.env
    compose=(docker compose -f compose.prod.yml -f "$ENV_DIR/heron.override.yml" -p heron)
    ;;
  mainnet)
    env_file=$ENV_DIR/heron-mainnet.env
    compose=(docker compose -f compose.prod.yml -f compose.mainnet.yml)
    ;;
  *)
    printf 'ERROR: target must be staging or mainnet\n' >&2
    exit 1
    ;;
esac

fail() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 1
}

[[ -d $REPO_DIR ]] || fail "stack directory not found: $REPO_DIR"
[[ -f $env_file ]] || fail "env file not found: $env_file"
cd -- "$REPO_DIR"
export HERON_ENV_FILE=$env_file

# ps only: never config, logs or inspect for Heron.
"${compose[@]}" ps -a
states=$("${compose[@]}" ps -a --format json)

bad=$(printf '%s\n' "$states" | python3 -c '
import json, sys
raw = sys.stdin.read().strip()
items = []
if raw:
    try:
        parsed = json.loads(raw)
        items = parsed if isinstance(parsed, list) else [parsed]
    except json.JSONDecodeError:
        items = [json.loads(line) for line in raw.splitlines() if line.strip()]
seen = {o.get("Service", "") for o in items}
expected = {"api", "worker", "oura_worker", "db", "redis", "init_oura_config", "oura"}
problems = []
missing = sorted(expected - seen)
if missing:
    problems.append("missing:" + ",".join(missing))
for o in items:
    svc = o.get("Service", "")
    state = (o.get("State") or "").lower()
    code = o.get("ExitCode") or 0
    if svc == "init_oura_config":
        if state == "running" or (state == "exited" and code == 0):
            continue
        problems.append("not-running:" + svc)
    elif state != "running":
        problems.append("not-running:" + svc)
print(" ".join(problems))
')

if [[ -n $bad ]]; then
  fail "container check failed: $bad"
fi
printf 'Stack check passed for target: %s\n' "$TARGET"

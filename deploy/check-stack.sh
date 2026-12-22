#!/usr/bin/env bash
# check-stack.sh: checks one Heron stack's container states with docker compose ps only and fails if a service is not running.
set -euo pipefail
umask 077

TARGET=${1:-}
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=targets.sh
source "$SCRIPT_DIR/targets.sh"
select_target "$TARGET" || exit 1
env_file=$TARGET_ENV_FILE

fail() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 1
}

[[ -d $REPO_DIR ]] || fail "stack directory not found: $REPO_DIR"
[[ -f $env_file ]] || fail "env file not found: $env_file"
cd -- "$REPO_DIR"
export HERON_ENV_FILE=$env_file
build_compose_cmd

# ps only: never config, logs or inspect for Heron.
"${COMPOSE_CMD[@]}" ps -a
states=$("${COMPOSE_CMD[@]}" ps -a --format json)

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
# db is not expected: every target runs on Supabase, where the bundled db is behind the bundled-db profile.
expected = {"api", "worker", "oura_worker", "redis", "init_oura_config", "oura"}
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

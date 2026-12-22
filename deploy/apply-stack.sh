#!/usr/bin/env bash
# apply-stack.sh: recreates one Heron target's stack from the server checkout with its env file, then runs check-stack.sh; prints no values.
set -euo pipefail
umask 077

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=targets.sh
source "$SCRIPT_DIR/targets.sh"
select_target "${1:-}"

[[ -d $REPO_DIR ]] || { printf 'ERROR: stack directory not found: %s\n' "$REPO_DIR" >&2; exit 1; }
[[ -f $TARGET_ENV_FILE ]] || { printf 'ERROR: env file not found: %s\n' "$TARGET_ENV_FILE" >&2; exit 1; }
for f in "${TARGET_FILES[@]}"; do
  case $f in
    /*) [[ -f $f ]] || { printf 'ERROR: compose override not found on the server: %s\n' "$f" >&2; exit 1; } ;;
  esac
done

cd -- "$REPO_DIR"
export HERON_ENV_FILE=$TARGET_ENV_FILE
build_compose_cmd
"${COMPOSE_CMD[@]}" up -d --build
bash "$SCRIPT_DIR/check-stack.sh" "$1"

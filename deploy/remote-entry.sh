#!/usr/bin/env bash
# remote-entry.sh: server-side forced command for one Heron deploy key; takes the target from authorized_keys and the mode from SSH_ORIGINAL_COMMAND, reads NAME=value lines from stdin, never prints values.
#
# authorized_keys line (one key per target, so a staging key can only ever touch staging):
#   command="bash /home/ubuntu/ofc-deploy/heron-cardano/deploy/remote-entry.sh staging",restrict ssh-ed25519 AAAA... gh-heron-staging
# Modes (SSH_ORIGINAL_COMMAND, whitelisted): validate | write-apply | rollback
# Only names listed in env.manifest (plus CONFIRM_KEY_CHANGE) are accepted on stdin.
set -euo pipefail
umask 077

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
TARGET=${1:-}
MODE=${SSH_ORIGINAL_COMMAND:-}

die() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 2
}

case $MODE in
  validate|write-apply|rollback) ;;
  *) die "mode must be validate, write-apply or rollback" ;;
esac

# shellcheck source=targets.sh
source "$SCRIPT_DIR/targets.sh"
select_target "$TARGET" || exit 2

if [[ $MODE != rollback ]]; then
  allowed=' CONFIRM_KEY_CHANGE '
  while IFS='|' read -r name _rest; do
    case $name in ''|'#'*) continue ;; esac
    allowed+="$name "
  done < "$SCRIPT_DIR/env.manifest"

  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    [[ -n $line ]] || continue
    name=${line%%=*}
    [[ $line == *=* && $name =~ ^[A-Z][A-Z0-9_]*$ ]] || die "malformed input line"
    [[ $allowed == *" $name "* ]] || die "unexpected name: $name"
    export "$name=${line#*=}"
  done
fi
exec </dev/null

export TARGET_ENV=$TARGET
# render-env.sh writes its change summary here; it lists names only.
export GITHUB_STEP_SUMMARY=/dev/stdout

case $MODE in
  validate)
    bash "$SCRIPT_DIR/render-env.sh" validate
    printf 'Validated for target %s. Nothing was written or restarted.\n' "$TARGET"
    ;;
  write-apply)
    bash "$SCRIPT_DIR/render-env.sh" write
    bash "$SCRIPT_DIR/apply-stack.sh" "$TARGET"
    ;;
  rollback)
    bash "$SCRIPT_DIR/render-env.sh" rollback
    bash "$SCRIPT_DIR/apply-stack.sh" "$TARGET"
    ;;
esac

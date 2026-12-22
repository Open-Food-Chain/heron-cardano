#!/usr/bin/env bash
# ssh-send.sh: runs on the GitHub-hosted runner; sends the manifest values from environment variables over SSH to the server's forced-command key and prints the server's output.
# Usage: ssh-send.sh validate|write-apply|rollback
# Needs in the job environment: DEPLOY_HOST, DEPLOY_USER, DEPLOY_SSH_KEY, DEPLOY_KNOWN_HOSTS, and the manifest values.
set -euo pipefail
umask 077

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
MANIFEST=$SCRIPT_DIR/env.manifest
MODE=${1:-}

die() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 1
}

case $MODE in
  validate|write-apply|rollback) ;;
  *) die "usage: ssh-send.sh validate|write-apply|rollback" ;;
esac
for v in DEPLOY_HOST DEPLOY_USER DEPLOY_SSH_KEY DEPLOY_KNOWN_HOSTS; do
  [[ -n ${!v:-} ]] || die "$v is empty in this Environment"
done

WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT
printf '%s\n' "$DEPLOY_SSH_KEY" > "$WORK/key"
printf '%s\n' "$DEPLOY_KNOWN_HOSTS" > "$WORK/known_hosts"
chmod 600 "$WORK/key" "$WORK/known_hosts"

emit() {
  local name val
  if [[ $MODE == rollback ]]; then
    return 0
  fi
  while IFS='|' read -r name _rest; do
    case $name in ''|'#'*) continue ;; esac
    val=${!name:-}
    if [[ -n $val ]]; then
      printf '%s=%s\n' "$name" "$val"
    fi
  done < "$MANIFEST"
  if [[ -n ${CONFIRM_KEY_CHANGE:-} ]]; then
    printf 'CONFIRM_KEY_CHANGE=%s\n' "$CONFIRM_KEY_CHANGE"
  fi
  return 0
}

emit | ssh -i "$WORK/key" \
  -o IdentitiesOnly=yes -o BatchMode=yes \
  -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$WORK/known_hosts" \
  -o ConnectTimeout=20 -o ServerAliveInterval=30 \
  "$DEPLOY_USER@$DEPLOY_HOST" "$MODE"

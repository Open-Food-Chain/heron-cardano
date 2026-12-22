#!/usr/bin/env bash
# targets.sh: single source of truth for each Heron deploy target (env file, expected network, compose project and files); sourced by render-env.sh, check-stack.sh and apply-stack.sh.
#
# Every target runs on the shared Lightsail host as its own compose project, so
# containers, volumes and networks never overlap:
#   staging     preprod  project heron          env heron.supabase.env
#   production  preprod  project heron-prod     env heron.prod.env
#   mainnet     mainnet  project heron-mainnet  env heron-mainnet.env   (name set by compose.mainnet.yml)
# The overrides live next to the env files on the server (ENV_DIR); the compose
# files come from the server checkout (REPO_DIR).

ENV_DIR=${HERON_ENV_DIR:-${HOME:-}/ofc-env}
REPO_DIR=${HERON_REPO_DIR:-${HOME:-}/ofc/heron-cardano}

TARGET_ENV_FILE=
TARGET_NETWORK=
TARGET_PROJECT=
TARGET_FILES=()

select_target() {
  case ${1:-} in
    staging)
      TARGET_ENV_FILE=$ENV_DIR/heron.supabase.env
      TARGET_NETWORK=preprod
      TARGET_PROJECT=heron
      TARGET_FILES=(compose.prod.yml "$ENV_DIR/heron.override.yml" "$ENV_DIR/heron.supabase.override.yml")
      ;;
    production)
      TARGET_ENV_FILE=$ENV_DIR/heron.prod.env
      TARGET_NETWORK=preprod
      TARGET_PROJECT=heron-prod
      TARGET_FILES=(compose.prod.yml "$ENV_DIR/heron.override.yml" "$ENV_DIR/heron.supabase.override.yml" "$ENV_DIR/heron.prod.override.yml")
      ;;
    mainnet)
      TARGET_ENV_FILE=$ENV_DIR/heron-mainnet.env
      TARGET_NETWORK=mainnet
      # compose.mainnet.yml sets "name: heron-mainnet"; never pass -p for it.
      TARGET_PROJECT=
      TARGET_FILES=(compose.prod.yml "$ENV_DIR/heron.supabase.override.yml" compose.mainnet.yml)
      ;;
    *)
      printf 'ERROR: TARGET_ENV must be staging, production or mainnet\n' >&2
      return 1
      ;;
  esac
}

# Fills COMPOSE_CMD with the docker compose command line for the selected target.
build_compose_cmd() {
  COMPOSE_CMD=(docker compose)
  local f
  for f in "${TARGET_FILES[@]}"; do
    COMPOSE_CMD+=(-f "$f")
  done
  if [[ -n $TARGET_PROJECT ]]; then
    COMPOSE_CMD+=(-p "$TARGET_PROJECT")
  fi
}

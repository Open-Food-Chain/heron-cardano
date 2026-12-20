#!/usr/bin/env bash
# render-env.sh: validates Heron env values for one target from environment variables and writes that target's env file, keeping one .prev copy.
set -euo pipefail
umask 077

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
MANIFEST=${ENV_MANIFEST:-$SCRIPT_DIR/env.manifest}
ENV_EXAMPLE=${ENV_EXAMPLE:-$SCRIPT_DIR/../.env.example}
ENV_DIR=${HERON_ENV_DIR:-${HOME:-}/ofc-env}
TARGET=${TARGET_ENV:-}
MODE=${1:-validate}
CONFIRM_TEXT='I understand the wallet becomes unreadable'

case $TARGET in
  staging)
    ENV_FILE=$ENV_DIR/heron.env
    EXPECT_NETWORK=preprod
    ;;
  mainnet)
    ENV_FILE=$ENV_DIR/heron-mainnet.env
    EXPECT_NETWORK=mainnet
    ;;
  *)
    printf 'ERROR: TARGET_ENV must be staging or mainnet\n' >&2
    exit 1
    ;;
esac
PREV_FILE=$ENV_FILE.prev

NAMES=()
REQUIRED=()
SEEN='|'

TMP_FILE=
TMP_PREV=

die() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 1
}

cleanup() {
  if [[ -n $TMP_FILE && -e $TMP_FILE ]]; then rm -f -- "$TMP_FILE"; fi
  if [[ -n $TMP_PREV && -e $TMP_PREV ]]; then rm -f -- "$TMP_PREV"; fi
  return 0
}
trap cleanup EXIT

load_manifest() {
  [[ -f $MANIFEST ]] || die "manifest not found: $MANIFEST"
  local line name kind req purpose
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    case $line in
      ''|'#'*) continue ;;
    esac
    IFS='|' read -r name kind req purpose <<< "$line" || die "malformed manifest line"
    [[ $name =~ ^[A-Z][A-Z0-9_]*$ ]] || die "bad variable name in manifest: $name"
    case $kind in
      secret|var) ;;
      *) die "bad kind in manifest for $name" ;;
    esac
    case $req in
      required|optional) ;;
      *) die "bad required flag in manifest for $name" ;;
    esac
    [[ -n ${purpose:-} ]] || die "missing purpose in manifest for $name"
    if [[ $SEEN == *"|$name|"* ]]; then
      die "duplicate name in manifest: $name"
    fi
    SEEN+="$name|"
    NAMES+=("$name")
    REQUIRED+=("$req")
  done < "$MANIFEST"
  [[ ${#NAMES[@]} -gt 0 ]] || die "manifest has no variables"
}

check_coverage() {
  [[ -f $ENV_EXAMPLE ]] || die ".env.example not found: $ENV_EXAMPLE"
  local line name missing=0
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    case $line in
      ''|'#'*) continue ;;
    esac
    name=${line%%=*}
    name=${name//[[:space:]]/}
    [[ -n $name ]] || continue
    if [[ $SEEN != *"|$name|"* ]]; then
      printf 'ERROR: .env.example variable missing from manifest: %s\n' "$name" >&2
      missing=1
    fi
  done < "$ENV_EXAMPLE"
  [[ $missing -eq 0 ]] || exit 1
}

validate_values() {
  local i name req val
  for i in "${!NAMES[@]}"; do
    name=${NAMES[$i]}
    req=${REQUIRED[$i]}
    val=${!name:-}
    case $val in
      *$'\n'*|*$'\r'*) die "value for $name must not contain a newline or carriage return" ;;
      *' '*) die "value for $name must not contain a space" ;;
      *$'\t'*) die "value for $name must not contain a tab" ;;
      *'$'*) die "value for $name must not contain a dollar sign" ;;
      *'`'*) die "value for $name must not contain a backtick" ;;
      \"*|\'*) die "value for $name must not start with a quote" ;;
    esac
    if [[ -z $val ]]; then
      [[ $req == optional ]] || die "required value is empty: $name"
      continue
    fi
    case $name in
      CARDANO_NETWORK)
        if [[ $val != "$EXPECT_NETWORK" ]]; then
          die "CARDANO_NETWORK must be $EXPECT_NETWORK for target $TARGET"
        fi
        ;;
      POSTGRES_PORT)
        [[ $val =~ ^[0-9]+$ ]] || die "POSTGRES_PORT must be digits only" ;;
      POSTGRES_SCHEMA)
        [[ $val =~ ^[a-z_][a-z0-9_]*$ ]] || die "POSTGRES_SCHEMA must start with a letter or underscore and use letters, digits or underscore" ;;
    esac
  done
}

existing_value() {
  local name=$1 file=$2 line=''
  [[ -f $file ]] || return 0
  line=$(grep -m1 -- "^${name}=" "$file" 2>/dev/null || true)
  [[ -n $line ]] || return 0
  printf '%s' "${line#*=}"
}

hash_value() {
  printf '%s' "$1" | sha256sum | cut -d' ' -f1
}

check_protected_key() {
  local new=${WALLET_ENCRYPTION_KEY:-} old
  [[ -n $new ]] || return 0
  [[ -f $ENV_FILE ]] || return 0
  old=$(existing_value WALLET_ENCRYPTION_KEY "$ENV_FILE")
  [[ -n $old ]] || return 0
  if [[ $(hash_value "$old") != "$(hash_value "$new")" ]]; then
    if [[ ${CONFIRM_KEY_CHANGE:-} != "$CONFIRM_TEXT" ]]; then
      die "WALLET_ENCRYPTION_KEY differs from the key in $ENV_FILE. Set confirm_key_change to the exact confirmation sentence to allow the change."
    fi
  fi
}

summary_append() {
  [[ -n ${GITHUB_STEP_SUMMARY:-} ]] || return 0
  printf '%s\n' "$1" >> "$GITHUB_STEP_SUMMARY"
}

write_env() {
  local i name val old written=0
  local -a changed_list=() unchanged_list=() empty_list=()
  mkdir -p -- "$ENV_DIR"
  chmod 700 -- "$ENV_DIR"
  TMP_FILE=$(mktemp "$ENV_DIR/.heron.env.XXXXXX")
  for i in "${!NAMES[@]}"; do
    name=${NAMES[$i]}
    val=${!name:-}
    if [[ -z $val ]]; then
      empty_list+=("$name")
      continue
    fi
    printf '%s=%s\n' "$name" "$val" >> "$TMP_FILE"
    written=$((written + 1))
    old=$(existing_value "$name" "$ENV_FILE")
    if [[ -n $old ]] && [[ $(hash_value "$old") == "$(hash_value "$val")" ]]; then
      unchanged_list+=("$name")
    else
      changed_list+=("$name")
    fi
  done
  [[ $written -gt 0 ]] || die "no values were written"
  chmod 600 -- "$TMP_FILE"
  if [[ -f $ENV_FILE ]]; then
    TMP_PREV=$(mktemp "$ENV_DIR/.heron.env.prev.XXXXXX")
    cp -- "$ENV_FILE" "$TMP_PREV"
    chmod 600 -- "$TMP_PREV"
    mv -f -- "$TMP_PREV" "$PREV_FILE"
    TMP_PREV=
  fi
  mv -f -- "$TMP_FILE" "$ENV_FILE"
  TMP_FILE=
  summary_append "## Heron env written"
  summary_append ""
  summary_append "- Target environment: $TARGET"
  summary_append "- Env file: $ENV_FILE"
  summary_append "- Set or changed: ${changed_list[*]:-none}"
  summary_append "- Unchanged: ${unchanged_list[*]:-none}"
  summary_append "- Empty optional: ${empty_list[*]:-none}"
}

rollback_env() {
  [[ -f $PREV_FILE ]] || die "no previous env file to restore: $PREV_FILE"
  mkdir -p -- "$ENV_DIR"
  chmod 700 -- "$ENV_DIR"
  TMP_FILE=$(mktemp "$ENV_DIR/.heron.env.XXXXXX")
  cp -- "$PREV_FILE" "$TMP_FILE"
  chmod 600 -- "$TMP_FILE"
  mv -f -- "$TMP_FILE" "$ENV_FILE"
  TMP_FILE=
  summary_append "## Heron env rolled back"
  summary_append ""
  summary_append "- Target environment: $TARGET"
  summary_append "- Restored $PREV_FILE into $ENV_FILE. No values are printed."
}

case $MODE in
  validate)
    load_manifest
    check_coverage
    validate_values
    check_protected_key
    ;;
  write)
    load_manifest
    check_coverage
    validate_values
    check_protected_key
    write_env
    ;;
  rollback)
    rollback_env
    ;;
  *)
    die "unknown mode: $MODE"
    ;;
esac

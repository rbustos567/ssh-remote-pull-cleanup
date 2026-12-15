#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${1:-${SCRIPT_DIR}/device_backup.conf}"

if [ ! -r "$CONFIG_FILE" ]; then
  printf '[%s] [ERROR] Cannot read configuration file: %s\n' \
    "$(date '+%Y-%m-%d %H:%M:%S')" "$CONFIG_FILE" >&2
  exit 1
fi

# shellcheck source=/dev/null
source "$CONFIG_FILE"

: "${DEVICE_USER:?Missing DEVICE_USER in $CONFIG_FILE}"
: "${DEVICE_IP:?Missing DEVICE_IP in $CONFIG_FILE}"
: "${DEVICE_PORT:?Missing DEVICE_PORT in $CONFIG_FILE}"
: "${SSH_KEY:?Missing SSH_KEY in $CONFIG_FILE}"
: "${REMOTE_ROOT:?Missing REMOTE_ROOT in $CONFIG_FILE}"
: "${LOCAL_ROOT:?Missing LOCAL_ROOT in $CONFIG_FILE}"
: "${LOG_DIR:?Missing LOG_DIR in $CONFIG_FILE}"
: "${PING_RETRIES:=5}"
: "${PING_WAIT_SEC:=3}"
: "${WAKE_CMD:=}"
: "${POST_WAKE_CMD:=}"

if ! declare -p BASE_DIRS >/dev/null 2>&1; then
  BASE_DIRS=()
fi

LOG_FILE="${LOG_DIR}/backup_$(date '+%Y-%m-%d').log"
mkdir -p "$LOG_DIR"

DEVICE_WOKEN=0

log_msg() {
  local level="$1"
  shift
  local ts
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  printf '[%s] [%s] %s\n' "$ts" "$level" "$*" | tee -a "$LOG_FILE"
}

wait_for_device() {
  local attempt=1
  while [ "$attempt" -le "$PING_RETRIES" ]; do
    if ping -c 1 -W 2 "$DEVICE_IP" >/dev/null 2>&1; then
      log_msg "INFO" "Device reachable at ${DEVICE_IP} (attempt ${attempt}/${PING_RETRIES})"
      return 0
    fi
    log_msg "WARN" "No ping response from ${DEVICE_IP} (attempt ${attempt}/${PING_RETRIES})"
    if [ "$attempt" -lt "$PING_RETRIES" ]; then
      sleep "$PING_WAIT_SEC"
    fi
    attempt=$((attempt + 1))
  done

  log_msg "ERROR" "Device unreachable after ${PING_RETRIES} attempts at ${DEVICE_IP}."
  return 1
}

run_post_wake_if_needed() {
  if [ "$DEVICE_WOKEN" -eq 1 ] && [ -n "$POST_WAKE_CMD" ]; then
    log_msg "INFO" "Running POST_WAKE_CMD: ${POST_WAKE_CMD}"
    set +e
    eval "$POST_WAKE_CMD"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
      log_msg "INFO" "POST_WAKE_CMD completed successfully."
    else
      log_msg "WARN" "POST_WAKE_CMD exited with status: $rc"
    fi
  fi
}

is_protected_dir() {
  local target_rel="$1"
  local base
  for base in "${BASE_DIRS[@]}"; do
    if [ "$target_rel" = "$base" ]; then
      return 0
    fi
  done
  return 1
}

log_msg "INFO" "=== Starting backup from ${DEVICE_USER}@${DEVICE_IP}:${DEVICE_PORT} (config: ${CONFIG_FILE}) ==="

if ! wait_for_device; then
  if [ -n "$WAKE_CMD" ]; then
    log_msg "INFO" "Attempting to wake device using WAKE_CMD: ${WAKE_CMD}"
    set +e
    eval "$WAKE_CMD"
    wake_rc=$?
    set -e
    if [ "$wake_rc" -ne 0 ]; then
      log_msg "ERROR" "WAKE_CMD failed with exit code: $wake_rc. Exiting."
      exit 1
    fi
    DEVICE_WOKEN=1
    log_msg "INFO" "Re-checking device availability after wake command..."
    if ! wait_for_device; then
      log_msg "ERROR" "Device still unreachable after WAKE_CMD. Exiting."
      exit 1
    fi
  else
    log_msg "ERROR" "WAKE_CMD is empty and device is unreachable. Exiting."
    exit 1
  fi
fi

# Collect remote file paths
mapfile -t REL_FILES < <(
  ssh -i "$SSH_KEY" -p "$DEVICE_PORT" "${DEVICE_USER}@${DEVICE_IP}" \
    "find ${REMOTE_ROOT} -type f"
)

if [ "${#REL_FILES[@]}" -eq 0 ]; then
  log_msg "INFO" "No files found under ${REMOTE_ROOT}. Nothing to copy."
  run_post_wake_if_needed
  log_msg "INFO" "=== Backup finished ==="
  exit 0
fi

for raw_path in "${REL_FILES[@]}"; do
  [ -n "$raw_path" ] || continue
  rel="${raw_path#${REMOTE_ROOT}/}"

  remote_file="${REMOTE_ROOT}/${rel}"
  local_file="${LOCAL_ROOT}/${rel}"
  local_dir="$(dirname "$local_file")"

  log_msg "INFO" "Processing file: ${rel}"
  mkdir -p "$local_dir"

  set +e
  scp -P "$DEVICE_PORT" -i "$SSH_KEY" "${DEVICE_USER}@${DEVICE_IP}:${remote_file}" "$local_file"
  rc=$?
  set -e

  if [ "$rc" -eq 0 ] && [ -s "$local_file" ]; then
    log_msg "INFO" "Copied ok: ${local_file}. Removing remote file: ${remote_file}"
    ssh -i "$SSH_KEY" -p "$DEVICE_PORT" "${DEVICE_USER}@${DEVICE_IP}" \
      "rm -f -- \"${remote_file}\""
    log_msg "INFO" "Removed remote file ok: ${remote_file}"
  else
    log_msg "ERROR" "Failed to copy (${rel}), exit code: $rc"
  fi
done

# Remove empty remote subdirectories not listed in BASE_DIRS
REMOTE_DIRS=()
mapfile -t REMOTE_DIRS < <(
  ssh -i "$SSH_KEY" -p "$DEVICE_PORT" "${DEVICE_USER}@${DEVICE_IP}" \
    "find ${REMOTE_ROOT} -mindepth 1 -type d -empty" || true
)

for dir_path in "${REMOTE_DIRS[@]}"; do
  [ -n "$dir_path" ] || continue
  dir_rel="${dir_path#${REMOTE_ROOT}/}"
  if ! is_protected_dir "$dir_rel"; then
    log_msg "INFO" "Removing empty remote subdirectory: ${dir_path}"
    ssh -i "$SSH_KEY" -p "$DEVICE_PORT" "${DEVICE_USER}@${DEVICE_IP}" \
      "rmdir -- \"${dir_path}\""
  fi
done

run_post_wake_if_needed
log_msg "INFO" "=== Backup finished ==="

#!/usr/bin/env bash
set -euo pipefail

GITHUB_REPO="${GITHUB_REPO:-}"
GITHUB_PAT="${GITHUB_PAT:-}"
RUNNER_NAME="${RUNNER_NAME:-render-oci-runner}"
RUNNER_LABELS="${RUNNER_LABELS:-self-hosted,render}"
RUNNER_WORK_DIR="${RUNNER_WORK_DIR:-/tmp/runner-work}"
STATE_FILE="${RUNNER_STATE_FILE:-/tmp/runner-state}"

if [ -z "$GITHUB_REPO" ]; then
  echo "ERROR: GITHUB_REPO environment variable is required (format: owner/repo)." >&2
  exit 1
fi

if [ -z "$GITHUB_PAT" ]; then
  echo "ERROR: GITHUB_PAT environment variable is required." >&2
  exit 1
fi

set_state() {
  printf '%s\n' "$1" > "$STATE_FILE"
}

mint_token() {
  local endpoint="$1"
  local response token
  response=$(curl -fsS -X POST \
    -H "Authorization: Bearer ${GITHUB_PAT}" \
    -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" \
    "https://api.github.com/repos/${GITHUB_REPO}/actions/runners/${endpoint}") || return 1

  token=$(printf '%s' "$response" | jq -r '.token // empty')
  if [ -z "$token" ]; then
    return 1
  fi
  printf '%s' "$token"
}

STOP_REQUESTED=0
RUNNER_PID=""
HEALTH_PID=""

cleanup() {
  STOP_REQUESTED=1
  set_state "deregistering"
  echo "[runner] Shutdown signal received; cleaning up..."

  if [ -n "$RUNNER_PID" ] && kill -0 "$RUNNER_PID" 2>/dev/null; then
    kill -TERM "$RUNNER_PID" 2>/dev/null || true
    wait "$RUNNER_PID" 2>/dev/null || true
  fi

  if [ -f "/opt/actions-runner/.runner" ]; then
    local remove_token=""
    if remove_token=$(mint_token "remove-token"); then
      ./config.sh remove --token "$remove_token" >/dev/null 2>&1 || true
      echo "[runner] Deregistered '${RUNNER_NAME}' from ${GITHUB_REPO}."
    else
      echo "[runner] Warning: could not mint remove-token during shutdown." >&2
    fi
  fi

  if [ -n "$HEALTH_PID" ] && kill -0 "$HEALTH_PID" 2>/dev/null; then
    kill -TERM "$HEALTH_PID" 2>/dev/null || true
  fi
  exit 0
}

trap cleanup SIGTERM SIGINT

set_state "starting"
python3 /opt/runner-control/health_server.py &
HEALTH_PID=$!

BACKOFF=15
while [ "$STOP_REQUESTED" -eq 0 ]; do
  set_state "registering"
  echo "[runner] Minting registration token for ${GITHUB_REPO}..."

  REG_TOKEN=""
  if ! REG_TOKEN=$(mint_token "registration-token"); then
    echo "[runner] Failed to mint registration token. Verify GITHUB_PAT has 'Administration: Read and write' on ${GITHUB_REPO}. Retrying in ${BACKOFF}s..." >&2
    sleep "$BACKOFF"
    if [ "$BACKOFF" -lt 60 ]; then
      BACKOFF=$((BACKOFF * 2))
    fi
    continue
  fi
  BACKOFF=15

  rm -rf "$RUNNER_WORK_DIR"
  mkdir -p "$RUNNER_WORK_DIR"

  ./config.sh \
    --url "https://github.com/${GITHUB_REPO}" \
    --token "$REG_TOKEN" \
    --name "$RUNNER_NAME" \
    --labels "$RUNNER_LABELS" \
    --work "$RUNNER_WORK_DIR" \
    --ephemeral \
    --unattended \
    --replace

  set_state "listening"
  echo "[runner] '${RUNNER_NAME}' registered (labels: ${RUNNER_LABELS}). Waiting for a job..."

  ./run.sh &
  RUNNER_PID=$!
  RUN_EXIT=0
  wait "$RUNNER_PID" || RUN_EXIT=$?
  RUNNER_PID=""

  rm -rf "$RUNNER_WORK_DIR"

  if [ "$STOP_REQUESTED" -ne 0 ]; then
    break
  fi

  set_state "cycling"
  echo "[runner] Ephemeral runner exited (code=${RUN_EXIT}). Re-registering in 3s..."
  sleep 3
done

#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${IMAGE:-s10-linux-dev:latest}"
CPUS="${CPUS:-6}"
MEMORY="${MEMORY:-6G}"
VOLUME="${VOLUME:-s10-linux-src}"

exec container run --rm -it \
  -c "$CPUS" \
  -m "$MEMORY" \
  -v "${SCRIPT_DIR}:/workspace" \
  -v "${VOLUME}:/src" \
  -w /workspace \
  "$IMAGE" \
  "${@:-/bin/bash}"

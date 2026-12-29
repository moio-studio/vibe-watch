#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

FQBN="${FQBN:-esp32:esp32:esp32c6:CDCOnBoot=cdc,FlashSize=16M,PartitionScheme=app3M_fat9M_16MB}"
PORT="${PORT:-}"
ACTION="${1:-compile}"

case "$ACTION" in
  compile)
    arduino-cli compile --fqbn "$FQBN" vibe_watch
    ;;
  upload)
    if [[ -z "$PORT" ]]; then
      echo "Usage: PORT=/dev/cu.usbmodemXXXX ./build.sh upload" >&2
      exit 1
    fi
    arduino-cli upload --port "$PORT" --fqbn "$FQBN" vibe_watch
    ;;
  *)
    echo "Usage: ./build.sh [compile|upload]" >&2
    exit 1
    ;;
esac

#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SUITE="${DEBIAN_SUITE:-bookworm}"
export DEBIAN_SUITE="$SUITE"
export TARGET_PARTITION=large-rootfs
export BUILD_DIR="${BUILD_DIR:-/build/msm8909-debian-large-rootfs}"
export OUT_DIR="${OUT_DIR:-$PROJECT_ROOT/out/mainline/$SUITE/debian-large-rootfs}"
exec bash "$PROJECT_ROOT/scripts/build_debian_cache.sh"

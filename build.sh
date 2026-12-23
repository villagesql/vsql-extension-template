#!/usr/bin/env bash
# Copyright (c) 2026 VillageSQL Contributors
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License, version 2.0,
# as published by the Free Software Foundation.

# Build this extension's VEB with cmake.
#
# Usage: ./build.sh   (takes no arguments; run from any directory)
#
# Environment:
#   VillageSQL_BUILD_DIR (required)
#       A VillageSQL from-source build tree, or a prebuilt install such as
#       ~/.villagesql/prebuilt (install.villagesql.com, INSTALL_METHOD=prebuilt).
#       The newest villagesql-extension-sdk-*/ in it, by modification time, is
#       the SDK the extension is built against.
#   VillageSQL_VEB_INSTALL_DIR (optional)
#       If set, the VEB is also installed (cmake --install) into this directory,
#       e.g. a build tree's veb_output_directory or the server's veb_dir.
#       If unset, the VEB is not installed, and a value cached by an earlier
#       run is dropped.
#
# Outputs:
#   build/            cmake build tree, next to this script. Its cmake cache is
#                     removed and reconfigured when the selected SDK changes.
#   build/<name>.veb  the extension bundle.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

BUILD_DIR="${SCRIPT_DIR}/build"
mkdir -p "${BUILD_DIR}"

if [[ -z "${VillageSQL_BUILD_DIR:-}" ]]; then
  echo "ERROR: VillageSQL_BUILD_DIR is not set." >&2
  exit 1
fi
if [[ ! -d "${VillageSQL_BUILD_DIR}" ]]; then
  echo "ERROR: VillageSQL_BUILD_DIR is not a directory: ${VillageSQL_BUILD_DIR}" >&2
  exit 1
fi

# Select the newest SDK by modification time (not alphabetical) to avoid
# version mismatch when multiple SDK versions exist in the directory. Works for
# both a build tree and a prebuilt install -- both hold villagesql-extension-sdk-*/.
SDK_DIR="$(ls -dt "${VillageSQL_BUILD_DIR}"/villagesql-extension-sdk-*/ 2>/dev/null | head -1)"
if [[ -z "${SDK_DIR}" ]]; then
  echo "ERROR: No villagesql-extension-sdk-* found in ${VillageSQL_BUILD_DIR}" >&2
  echo "  Expected a VillageSQL build tree or a prebuilt install there." >&2
  exit 1
fi
# Strip any trailing slash so cache comparisons are stable.
SDK_DIR="${SDK_DIR%/}"
echo "[build] selected SDK: ${SDK_DIR}"

# The SDK selection must win on EVERY build, not just the first configure.
# cmake caches VillageSQL_SDK_DIR, and FindVillageSQL.cmake also has a glob-based
# fallback (Method 1) keyed off VillageSQL_BUILD_DIR that can resolve a different
# (possibly stale) SDK. To make the freshly-selected SDK authoritative without
# any manual cache-clearing:
#   - if the cached SDK differs from what we just selected, wipe the cache so the
#     new selection can't be silently overridden by a frozen value;
#   - do NOT pass VillageSQL_BUILD_DIR, so FindVillageSQL's glob fallback stays
#     off and only our explicit SDK_DIR (Method 2) is used.
CACHE_FILE="${BUILD_DIR}/CMakeCache.txt"
if [[ -f "${CACHE_FILE}" ]]; then
  CACHED_SDK="$(sed -n 's/^VillageSQL_SDK_DIR:[^=]*=//p' "${CACHE_FILE}" | head -1)"
  CACHED_SDK="${CACHED_SDK%/}"
  if [[ "${CACHED_SDK}" != "${SDK_DIR}" ]]; then
    echo "[build] SDK changed (cached: '${CACHED_SDK:-none}') -- reconfiguring clean"
    rm -f "${CACHE_FILE}"
  fi
fi

VEB_INSTALL_DIR="${VillageSQL_VEB_INSTALL_DIR:-}"

# When unset, remove any value cached by an earlier configure; the SDK adds an
# install rule whenever the variable is defined, even if empty.
if [[ -n "${VEB_INSTALL_DIR}" ]]; then
  VEB_INSTALL_ARG=(-DVillageSQL_VEB_INSTALL_DIR:PATH="${VEB_INSTALL_DIR}")
else
  VEB_INSTALL_ARG=(-UVillageSQL_VEB_INSTALL_DIR)
fi

cmake -S "${SCRIPT_DIR}" -B "${BUILD_DIR}" \
  -DVillageSQL_SDK_DIR:PATH="${SDK_DIR}" \
  "${VEB_INSTALL_ARG[@]}"

cmake --build "${BUILD_DIR}" -- -j"$(sysctl -n hw.logicalcpu 2>/dev/null || nproc)"

echo ""
echo "Build complete. VEB file:"
ls -lh "${BUILD_DIR}/"*.veb 2>/dev/null || \
  find "${BUILD_DIR}" -name "*.veb" -print

if [[ -n "${VEB_INSTALL_DIR}" ]]; then
  echo ""
  echo "[build] installing VEB to ${VEB_INSTALL_DIR}"
  cmake --install "${BUILD_DIR}"
else
  echo "[build] VillageSQL_VEB_INSTALL_DIR not set -- VEB not installed"
fi

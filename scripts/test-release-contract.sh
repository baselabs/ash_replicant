#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

set -euo pipefail

if [[ "${1:-}" == "--check" ]]; then
  shift
fi

if ! result="$(
  MIX_ENV="${MIX_ENV:-dev}" mix run --no-start --no-compile --no-deps-check -e '
    Code.require_file("scripts/test_release_contract.exs")
  ' -- "$@" 2>&1
)"; then
  printf '%s\n' "$result" >&2
  echo "release contract self-tests failed" >&2
  exit 1
fi

normalized_result="$(
  printf '%s\n' "$result" |
    sed $'s/\033\\[[0-9;]*m//g' |
    sed '/^Waiting for lock on the build directory /d'
)"

if ! [[ "$normalized_result" =~ ^release\ contract\ self-tests:\ PASS\ \([1-9][0-9]*\ checks\)$ ]]; then
  printf '%s\n' "$normalized_result" >&2
  echo "release contract self-tests printed output other than the single PASS line" >&2
  exit 1
fi
printf '%s\n' "$normalized_result"

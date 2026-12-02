#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

set -euo pipefail

if [[ "${1:-}" == "--check" ]]; then
  shift
fi

runner=(mix run --no-start --no-compile --no-deps-check)
if [[ "${1:-}" == --source ]]; then
  runner=(elixir -r scripts/ci/load-source-tools.exs)
fi

if ! result="$(MIX_ENV="${MIX_ENV:-dev}" "${runner[@]}" scripts/test_release_contract.exs "$@" 2>&1)"; then
  printf '%s\n' "$result" >&2
  echo "release contract self-tests failed" >&2
  exit 1
fi

normalized_result="$result"
if [[ "${1:-}" != --source ]]; then
  normalized_result="$(
    printf '%s\n' "$result" |
      sed $'s/\033\\[[0-9;]*m//g' |
      sed '/^Waiting for lock on the build directory /d'
  )"
fi

if ! [[ "$normalized_result" =~ ^release\ contract\ self-tests:\ PASS\ \([1-9][0-9]*\ checks\)$ ]]; then
  printf '%s\n' "$result" >&2
  echo "release contract self-tests printed output other than the single PASS line" >&2
  exit 1
fi
printf '%s\n' "$normalized_result"

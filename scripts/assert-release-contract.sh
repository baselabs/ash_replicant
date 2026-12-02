#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

set -euo pipefail

if [[ "${1:-}" == "--check" ]]; then
  shift
  exec scripts/test-release-contract.sh "$@"
fi

runner=(mix run --no-start --no-compile --no-deps-check)
case "${1:-}" in
  --source|--lock) runner=(elixir -r scripts/ci/load-source-tools.exs) ;;
esac

if ! validator_output="$(
  "${runner[@]}" -r scripts/assert_release_contract.exs -e '
    result = AshReplicant.ReleaseContract.run_cli(System.argv())
    System.halt(if result == :ok, do: 0, else: 1)
  ' -- "$@" 2>&1
)"; then
  printf '%s\n' "$validator_output" >&2
  echo "release contract validation failed" >&2
  exit 1
fi

if [[ -n "$validator_output" ]]; then
  printf '%s\n' "$validator_output" >&2
  echo "release contract validator emitted diagnostics" >&2
  exit 1
fi

echo "release contract: PASS"

#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

set -euo pipefail

capture=''
if [[ "${1:-}" == --capture ]]; then
  capture="$2"
  shift 2
fi

# Only the structural formatter writes to this channel. Raw test output
# stays in the calling runner's private capture.
directory="$(mktemp -d)"
export ASH_REPLICANT_TEST_PROGRESS="$directory/progress"
reader=''
cleanup() {
  if [[ -n "$reader" ]]; then
    kill "$reader" 2>/dev/null || true
    wait "$reader" 2>/dev/null || true
  fi
  rm -rf "$directory"
}
trap cleanup EXIT

mkfifo "$ASH_REPLICANT_TEST_PROGRESS"
cat "$ASH_REPLICANT_TEST_PROGRESS" &
reader=$!
# Keep the FIFO open across compilation and across the mutation runner's
# many test invocations. Close this descriptor in the command tree.
exec {progress_fd}>"$ASH_REPLICANT_TEST_PROGRESS"
status=0
if [[ -n "$capture" ]]; then
  "$@" {progress_fd}>&- >"$capture" 2>&1 || status=$?
else
  "$@" {progress_fd}>&- || status=$?
fi
exec {progress_fd}>&-
wait "$reader"
reader=''
cleanup
trap - EXIT
exit "$status"

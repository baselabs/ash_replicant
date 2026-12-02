#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

set -euo pipefail

scope="${1:-}"
if [[ "$#" -gt 1 || ( -n "$scope" && "$scope" != --source && "$scope" != --runtime ) ]]; then
  echo 'usage: test-release-checkers.sh [--source|--runtime]' >&2
  exit 2
fi

fixture_dir="$(mktemp -d "${TMPDIR:-/tmp}/ash-replicant-checker-fixtures.XXXXXX")"
fixture_test="test/.release_checker_fixture_$$.exs"
trap 'rm -rf "$fixture_dir"; rm -f "$fixture_test"' EXIT

# The selector lives in mix.exs. Evaluate that declaration without running
# app.config or loading any dependency or product build.
selector_requirement() {
  elixir -e '
    Mix.start()
    [dependency] = System.argv()

    Mix.Project.in_project(:ash_replicant, ".", fn _project ->
      Mix.Project.config()
      |> Keyword.fetch!(:deps)
      |> List.keyfind!(String.to_existing_atom(dependency), 0)
      |> elem(1)
      |> IO.write()
    end)
  ' -- "$1"
}

assert_rejected_selector() {
  local dependency="$1" variable="$2" selector="$3" forbidden="$4" output
  if output="$(export "$variable=$selector"; selector_requirement "$dependency" 2>&1)" ||
    [[ "$output" != *"must be a semantic version matching"* || "$output" == *"$forbidden"* ]]; then
    printf '%s\n' "$output" >&2
    echo "$dependency selector guard did not reject the input structurally" >&2
    exit 1
  fi
}

if [[ "$scope" != --runtime ]]; then
  printf 'Result: 2 passed\n' > "$fixture_dir/positive.txt"
  scripts/assert-exunit-output.sh "$fixture_dir/positive.txt" >/dev/null

  printf 'Result: 2 passed, 1 excluded\n' > "$fixture_dir/intentional-exclusion.txt"
  scripts/assert-exunit-output.sh "$fixture_dir/intentional-exclusion.txt" --allow-excluded >/dev/null

  for fixture in zero excluded skipped failed invalid masked masked_reverse missing; do
    case "$fixture" in
      zero) printf 'Result: \n' > "$fixture_dir/$fixture.txt" ;;
      excluded) printf 'Result: 1 passed, 1 excluded\n' > "$fixture_dir/$fixture.txt" ;;
      skipped) printf 'Result: 1 passed, 1 skipped\n' > "$fixture_dir/$fixture.txt" ;;
      failed) printf 'Result: 1 passed, 1 failed\n' > "$fixture_dir/$fixture.txt" ;;
      invalid) printf 'Result: 1 passed, 1 invalid\n' > "$fixture_dir/$fixture.txt" ;;
      masked) printf 'Result: 1 passed, 1 skipped\nResult: 1 passed\n' > "$fixture_dir/$fixture.txt" ;;
      masked_reverse) printf 'Result: 1 passed\nResult: 1 passed, 1 skipped\n' > "$fixture_dir/$fixture.txt" ;;
      missing) printf 'Finished without a result summary\n' > "$fixture_dir/$fixture.txt" ;;
    esac

    if scripts/assert-exunit-output.sh "$fixture_dir/$fixture.txt" >/dev/null 2>&1; then
      echo "ExUnit checker accepted a negative fixture" >&2
      exit 1
    fi

    if [[ "$fixture" != "excluded" ]] && \
      scripts/assert-exunit-output.sh "$fixture_dir/$fixture.txt" --allow-excluded >/dev/null 2>&1; then
      echo "ExUnit checker accepted a negative fixture with exclusions authorized" >&2
      exit 1
    fi
  done

  if scripts/assert-exunit-output.sh "$fixture_dir/intentional-exclusion.txt" >/dev/null 2>&1; then
    echo "ExUnit evidence checker accepted an exclusion without explicit authorization" >&2
    exit 1
  fi

  scripts/assert-dependency-version.sh ash >/dev/null
  root="$(pwd)"
  (cd test/fixtures/release_checker && "$root/scripts/assert-dependency-version.sh" ash) >/dev/null
  scripts/assert-dependency-version.sh --lock test/fixtures/release_checker/recorded.lock ash '== 3.34.6' >/dev/null
  recorded_lock_exit=0
  recorded_lock_output="$(scripts/assert-dependency-version.sh --lock test/fixtures/release_checker/recorded.lock ash 2>&1)" || recorded_lock_exit=$?
  if [[ "$recorded_lock_exit" -ne 1 || "$recorded_lock_output" != *"dependency version does not satisfy requirement"* ]]; then
    printf '%s\n' "$recorded_lock_output" >&2
    echo "dependency checker did not reject the recorded Ash version against the public requirement" >&2
    exit 1
  fi
  scripts/assert-dependency-version.sh replicant >/dev/null
  scripts/assert-dependency-version.sh ash_onetime >/dev/null
  scripts/assert-dependency-version.sh db_connection >/dev/null

  if scripts/assert-dependency-version.sh ash '== 0.0.0' >/dev/null 2>&1; then
    echo "dependency checker accepted a nonmatching requirement" >&2
    exit 1
  fi

  requirement_sentinel="ASH_REPLICANT_REQUIREMENT_SENTINEL"
  set +e
  requirement_output="$(scripts/assert-dependency-version.sh ash "$requirement_sentinel" 2>&1)"
  requirement_exit=$?
  set -e

  if [[ "$requirement_exit" -ne 2 ]] || [[ "$requirement_output" != *"assertion input is invalid"* ]] || [[ "$requirement_output" == *"$requirement_sentinel"* ]]; then
    printf '%s\n' "$requirement_output" >&2
    echo "dependency checker did not reject malformed input structurally" >&2
    exit 1
  fi

  pins="$(scripts/toolchain.sh)"
  elixir_pin=""
  erlang_pin=""
  while IFS='=' read -r name version; do
    case "$name" in
      elixir) elixir_pin="$version" ;;
      otp) erlang_pin="$version" ;;
    esac
  done <<< "$pins"
  [[ -n "$elixir_pin" && -n "$erlang_pin" ]]
  scripts/toolchain.sh --installed "elixir=$elixir_pin" "erlang=$erlang_pin" >/dev/null

  for mismatch in elixir erlang elixir_build; do
    want_elixir="$elixir_pin"
    want_otp="$erlang_pin"
    case "$mismatch" in
      elixir) want_elixir="0.0.0-otp-${elixir_pin##*-otp-}" ;;
      erlang) want_otp="0.0.0" ;;
      elixir_build) want_elixir="${elixir_pin%-otp-*}-otp-0" ;;
    esac
    if runtime_output="$(scripts/toolchain.sh --installed "elixir=$want_elixir" "erlang=$want_otp" 2>&1)"; then
      printf '%s\n' "$runtime_output" >&2
      echo "runtime checker accepted a single-axis mismatch" >&2
      exit 1
    fi
    if [[ "$runtime_output" != *'.tool-versions requires'* ]]; then
      printf '%s\n' "$runtime_output" >&2
      echo "runtime checker failed without observing the mismatch" >&2
      exit 1
    fi
  done

  selector_sentinel="ASH_REPLICANT_SELECTOR_SENTINEL"
  assert_rejected_selector ash ASH_REPLICANT_ASH_VERSION "$selector_sentinel" "$selector_sentinel"
  assert_rejected_selector ash ASH_REPLICANT_ASH_VERSION '4.0.0-rc.0' 'because mix.lock'
  assert_rejected_selector replicant ASH_REPLICANT_REPLICANT_VERSION "$selector_sentinel" "$selector_sentinel"
  assert_rejected_selector replicant ASH_REPLICANT_REPLICANT_VERSION '5.0.0-rc.0' 'because mix.lock'
  assert_rejected_selector replicant ASH_REPLICANT_REPLICANT_VERSION '3.1.0' 'because mix.lock'

  for pair in ash:ASH_REPLICANT_ASH_VERSION replicant:ASH_REPLICANT_REPLICANT_VERSION ash_onetime:ASH_REPLICANT_ONETIME_VERSION; do
    dependency="${pair%%:*}"
    variable="${pair#*:}"
    public_requirement="$(elixir scripts/dependency-requirements.exs --requirement "$dependency")"
    floor="$(elixir scripts/dependency-requirements.exs --floor "$dependency")"

    for selector in unset '' latest "$floor"; do
      expected="$public_requirement"
      if [[ "$selector" == "$floor" ]]; then
        expected="== $floor"
      fi

      if ! selected_requirement="$(
        unset "$variable"
        if [[ "$selector" != unset ]]; then
          export "$variable=$selector"
        fi
        selector_requirement "$dependency" 2>&1
      )" || [[ "$selected_requirement" != "$expected" ]]; then
        printf '%s\n' "$selected_requirement" >&2
        echo "$dependency selector did not produce the expected requirement alone" >&2
        exit 1
      fi
    done
  done

  scripts/test-newest-dependency.sh

  for dependency_name in ASH_REPLICANT_DEPENDENCY_SENTINEL ash_replicant_missing_dependency; do
    dependency_exit=0
    dependency_output="$(scripts/assert-dependency-version.sh "$dependency_name" '>= 0.0.0' 2>&1)" || dependency_exit=$?
    if [[ "$dependency_exit" -eq 0 ]] || [[ "$dependency_output" == *"$dependency_name"* ]]; then
      printf '%s\n' "$dependency_output" >&2
      echo "dependency assertion did not refuse invalid or absent input structurally" >&2
      exit 1
    fi
  done
  python3 -B -m unittest discover -v -s scripts -p 'test_postgres_lanes.py'

fi

if [[ "$scope" != --source ]]; then
  env -u ASH_REPLICANT_TEST_URL MIX_ENV=test mix run --no-start --no-compile --no-deps-check -e '
    Application.put_env(:ash_replicant, :forbid_test_repo_start?, true)
    key = AshReplicant.TestRepo.start_attempt_key()
    :persistent_term.erase(key)

    _config = AshReplicant.TestRepo.config()

    if :persistent_term.get(key, false) do
      IO.puts(:stderr, "runtime configuration read counted as a Repo start")
      System.halt(1)
    end

    {:ok, []} = AshReplicant.TestRepo.init(:supervisor, [])

    unless :persistent_term.get(key, false) do
      IO.puts(:stderr, "supervisor initialization was not counted as a Repo start")
      System.halt(1)
    end
  ' >/dev/null

  scripts/test-ash-onetime-migration-checker.sh >/dev/null

  printf '%s\n' \
    'defmodule AshReplicant.ReleaseCheckerFixtureTest do' \
    '  use ExUnit.Case, async: false' \
    '  test "background crashes stay structural" do' \
    '    spawn(fn -> raise "ASH_REPLICANT_BACKGROUND_SENTINEL\n    test/#{Path.basename(__ENV__.file)}:4111111111111111: injected value\n    test/#{Path.basename(__ENV__.file)}:912345: injected value" end)' \
    '    Process.sleep(100)' \
    '    assert true' \
    '  end' \
    'end' > "$fixture_test"

  set +e
  structural_output="$(env -u ASH_REPLICANT_TEST_URL TMPDIR="$fixture_dir" scripts/run-structural-tests.sh "$fixture_test" 2>&1)"
  structural_exit=$?
  set -e

  # Prove the privacy assertion detects removal of the exact source-line bound.
  # This runs the same real crash; the copied runner's output stays captured.
  privacy_mutant="$fixture_dir/structural-values-mutant.sh"
  python3 -B - "$privacy_mutant" <<'PYTHON'
from pathlib import Path
import sys

source = Path("scripts/run-structural-tests.sh").read_text()
guard = "        if not 1 <= number <= source_lines[relative]:\n            continue\n"
if source.count(guard) != 1:
    raise SystemExit("source-line privacy mutation anchor is invalid")
Path(sys.argv[1]).write_text(source.replace(guard, ""))
PYTHON
  privacy_exit=0
  privacy_output="$(env -u ASH_REPLICANT_TEST_URL TMPDIR="$fixture_dir" bash "$privacy_mutant" "$fixture_test" 2>&1)" || privacy_exit=$?

  rm -f "$fixture_test"

  if [[ "$privacy_exit" -eq 0 ]] || [[ "$privacy_output" != *"ERROR-SITE: $fixture_test:912345"* ]]; then
    echo "source-line privacy assertion did not detect its exact guard mutation" >&2
    exit 1
  fi

  if [[ "$structural_exit" -eq 0 ]] ||
    [[ "$structural_output" == *"ASH_REPLICANT_BACKGROUND_SENTINEL"* ]] ||
    [[ "$structural_output" == *"4111111111111111"* ]] ||
    [[ "$structural_output" == *"912345"* ]] ||
    [[ "$structural_output" != *"uncontrolled structural errors: logger="* ]] ||
    [[ "$structural_output" != *" exception="* ]] ||
    [[ "$structural_output" != *"ERROR-SITE: $fixture_test:4"* ]]; then
    echo "uncontrolled process crash was not rejected structurally" >&2
    exit 1
  fi

  printf '%s\n' \
    'defmodule AshReplicant.ReleaseCheckerFixtureTest do' \
    '  use ExUnit.Case, async: false' \
    '  test "assertion failures stay structural" do' \
    '    assert "ASH_REPLICANT_ASSERTION_SENTINEL" == "different"' \
    '  end' \
    'end' > "$fixture_test"

  set +e
  structural_output="$(env -u ASH_REPLICANT_TEST_URL TMPDIR="$fixture_dir" scripts/run-structural-tests.sh "$fixture_test" 2>&1)"
  structural_exit=$?
  set -e

  rm -f "$fixture_test"

  if [[ "$structural_exit" -eq 0 ]] || [[ "$structural_output" == *"ASH_REPLICANT_ASSERTION_SENTINEL"* ]] || [[ "$structural_output" == *"different"* ]]; then
    echo "assertion failure was not rejected structurally" >&2
    exit 1
  fi

fi

echo "release checker self-tests: PASS"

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
      echo "runtime checker accepted a single-axis mismatch" >&2
      exit 1
    fi
    if [[ "$runtime_output" != *'.tool-versions requires'* ]]; then
      echo "runtime checker failed without observing the mismatch" >&2
      exit 1
    fi
  done

  selector_sentinel="ASH_REPLICANT_SELECTOR_SENTINEL"
  set +e
  selector_output="$(ASH_REPLICANT_ASH_VERSION="$selector_sentinel" mix run --no-start --no-compile --no-deps-check -e ':ok' 2>&1)"
  selector_exit=$?
  set -e

  if [[ "$selector_exit" -eq 0 ]] || [[ "$selector_output" != *"must be a semantic version matching"* ]] || [[ "$selector_output" == *"$selector_sentinel"* ]]; then
    echo "Ash selector guard did not fail structurally" >&2
    exit 1
  fi

  set +e
  ash4_output="$(ASH_REPLICANT_ASH_VERSION='4.0.0-rc.0' mix run --no-start --no-compile --no-deps-check -e ':ok' 2>&1)"
  ash4_exit=$?
  set -e

  if [[ "$ash4_exit" -eq 0 ]] || [[ "$ash4_output" != *"must be a semantic version matching"* ]] || [[ "$ash4_output" == *"because mix.lock"* ]]; then
    echo "Ash major guard did not reject before dependency resolution" >&2
    exit 1
  fi

  public_requirement="$(elixir scripts/dependency-requirements.exs --requirement ash)"
  floor="$(elixir scripts/dependency-requirements.exs --floor ash)"

  for selector in unset empty latest; do
    case "$selector" in
      unset)
        selected_requirement="$(env -u ASH_REPLICANT_ASH_VERSION mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:ash, 0) |> elem(1) |> IO.write()')"
        ;;
      empty)
        selected_requirement="$(ASH_REPLICANT_ASH_VERSION='' mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:ash, 0) |> elem(1) |> IO.write()')"
        ;;
      latest)
        selected_requirement="$(ASH_REPLICANT_ASH_VERSION=latest mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:ash, 0) |> elem(1) |> IO.write()')"
        ;;
    esac

    if [[ "$selected_requirement" != "$public_requirement" ]]; then
      echo "public Ash selector mode changed its requirement" >&2
      exit 1
    fi
  done

  floor_requirement="$(ASH_REPLICANT_ASH_VERSION="$floor" mix run --no-start --no-compile --no-deps-check -e '
    Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:ash, 0) |> elem(1) |> IO.write()')"

  if [[ "$floor_requirement" != "== $floor" ]]; then
    echo "exact Ash floor selector did not produce an exact requirement" >&2
    exit 1
  fi

  set +e
  replicant_selector_output="$(ASH_REPLICANT_REPLICANT_VERSION="$selector_sentinel" mix run --no-start --no-compile --no-deps-check -e ':ok' 2>&1)"
  replicant_selector_exit=$?
  set -e

  if [[ "$replicant_selector_exit" -eq 0 ]] || [[ "$replicant_selector_output" != *"must be a semantic version matching"* ]] || [[ "$replicant_selector_output" == *"$selector_sentinel"* ]]; then
    echo "Replicant selector guard did not fail structurally" >&2
    exit 1
  fi

  set +e
  replicant_major_output="$(ASH_REPLICANT_REPLICANT_VERSION='5.0.0-rc.0' mix run --no-start --no-compile --no-deps-check -e ':ok' 2>&1)"
  replicant_major_exit=$?
  set -e

  if [[ "$replicant_major_exit" -eq 0 ]] || [[ "$replicant_major_output" != *"must be a semantic version matching"* ]] || [[ "$replicant_major_output" == *"because mix.lock"* ]]; then
    echo "Replicant major guard did not reject before dependency resolution" >&2
    exit 1
  fi

  set +e
  replicant_old_output="$(ASH_REPLICANT_REPLICANT_VERSION='3.1.0' mix run --no-start --no-compile --no-deps-check -e ':ok' 2>&1)"
  replicant_old_exit=$?
  set -e

  if [[ "$replicant_old_exit" -eq 0 ]] || [[ "$replicant_old_output" != *"must be a semantic version matching"* ]] || [[ "$replicant_old_output" == *"because mix.lock"* ]]; then
    echo "Replicant floor guard did not reject before dependency resolution" >&2
    exit 1
  fi

  replicant_public_requirement="$(elixir scripts/dependency-requirements.exs --requirement replicant)"
  replicant_floor="$(elixir scripts/dependency-requirements.exs --floor replicant)"

  for selector in unset empty latest; do
    case "$selector" in
      unset)
        selected_requirement="$(env -u ASH_REPLICANT_REPLICANT_VERSION mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:replicant, 0) |> elem(1) |> IO.write()')"
        ;;
      empty)
        selected_requirement="$(ASH_REPLICANT_REPLICANT_VERSION='' mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:replicant, 0) |> elem(1) |> IO.write()')"
        ;;
      latest)
        selected_requirement="$(ASH_REPLICANT_REPLICANT_VERSION=latest mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:replicant, 0) |> elem(1) |> IO.write()')"
        ;;
    esac

    if [[ "$selected_requirement" != "$replicant_public_requirement" ]]; then
      echo "public Replicant selector mode changed its requirement" >&2
      exit 1
    fi
  done

  replicant_floor_requirement="$(ASH_REPLICANT_REPLICANT_VERSION="$replicant_floor" mix run --no-start --no-compile --no-deps-check -e '
    Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:replicant, 0) |> elem(1) |> IO.write()')"

  if [[ "$replicant_floor_requirement" != "== $replicant_floor" ]]; then
    echo "exact Replicant floor selector did not produce an exact requirement" >&2
    exit 1
  fi

  onetime_public_requirement="$(elixir scripts/dependency-requirements.exs --requirement ash_onetime)"
  onetime_floor="$(elixir scripts/dependency-requirements.exs --floor ash_onetime)"

  for selector in unset empty latest; do
    case "$selector" in
      unset)
        selected_requirement="$(env -u ASH_REPLICANT_ONETIME_VERSION mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:ash_onetime, 0) |> elem(1) |> IO.write()')"
        ;;
      empty)
        selected_requirement="$(ASH_REPLICANT_ONETIME_VERSION='' mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:ash_onetime, 0) |> elem(1) |> IO.write()')"
        ;;
      latest)
        selected_requirement="$(ASH_REPLICANT_ONETIME_VERSION=latest mix run --no-start --no-compile --no-deps-check -e '
          Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:ash_onetime, 0) |> elem(1) |> IO.write()')"
        ;;
    esac

    if [[ "$selected_requirement" != "$onetime_public_requirement" ]]; then
      echo "public AshOnetime selector mode changed its requirement" >&2
      exit 1
    fi
  done

  onetime_floor_requirement="$(ASH_REPLICANT_ONETIME_VERSION="$onetime_floor" mix run --no-start --no-compile --no-deps-check -e '
    Mix.Project.config() |> Keyword.fetch!(:deps) |> List.keyfind!(:ash_onetime, 0) |> elem(1) |> IO.write()')"

  if [[ "$onetime_floor_requirement" != "== $onetime_floor" ]]; then
    echo "exact AshOnetime floor selector did not produce an exact requirement" >&2
    exit 1
  fi

  scripts/test-newest-dependency.sh

  for dependency_name in ASH_REPLICANT_DEPENDENCY_SENTINEL ash_replicant_missing_dependency; do
    dependency_exit=0
    dependency_output="$(scripts/assert-dependency-version.sh "$dependency_name" '>= 0.0.0' 2>&1)" || dependency_exit=$?
    if [[ "$dependency_exit" -eq 0 ]] || [[ "$dependency_output" == *"$dependency_name"* ]]; then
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

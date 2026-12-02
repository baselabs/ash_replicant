#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

set -euo pipefail

# Format imports dependency configuration, so fetch the lock before formatting.
mix deps.get --check-locked
mix format --check-formatted
mix deps.compile --include-children credo sobelow mix_audit
mix run --no-start --no-compile --no-deps-check -e '
  Mix.Task.run("credo", ["--strict"])
  Mix.Task.run("sobelow", ["--exit", "medium", "--no-router", "--skip"])
'
pipx run --spec 'reuse[charset-normalizer]==6.3.0' reuse lint -q

# Let Hex expand the same files and requirements it uses to build the archive.
# `mix run` prunes the Hex archive from the code path, so read the metadata that
# `mix hex.build --unpack` writes instead of calling Hex's task module.
package_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ash-replicant-package.XXXXXX")"
trap 'rm -rf -- "$package_dir"' EXIT
env -u ASH_REPLICANT_ASH_VERSION -u ASH_REPLICANT_REPLICANT_VERSION -u ASH_REPLICANT_ONETIME_VERSION \
  mix hex.build --unpack --output "$package_dir/unpacked"
elixir -e '
  [package_dir] = System.argv()
  {:ok, metadata} = :file.consult(Path.join(package_dir, "hex_metadata.config"))
  meta = Map.new(metadata)
  declaration = ".github/hex-packages.json" |> File.read!() |> JSON.decode!()
  files = meta["files"] |> Enum.reject(&File.dir?/1) |> Enum.sort()

  requirements =
    Map.new(meta["requirements"], fn requirement ->
      requirement = Map.new(requirement)

      {requirement["name"],
       %{
         "app" => requirement["app"],
         "optional" => requirement["optional"],
         "requirement" => requirement["requirement"],
         "repository" => requirement["repository"]
       }}
    end)

  expected = %{
    "app" => meta["app"],
    "directory" => ".",
    "files" => files,
    "requirements" => requirements
  }

  unless declaration == %{meta["name"] => expected} do
    raise "Hex package declaration differs from Hex metadata"
  end
' "$package_dir/unpacked"
rm -rf -- "$package_dir"
trap - EXIT
scripts/assert-release-contract.sh --source

# Audit the three distinct locks once each. The compatibility matrix reuses
# the current lock on several servers and uses these same selector values.
mix deps.audit
scripts/audit-fixtures.sh
scripts/test-release-checkers.sh --source

lanes="$(elixir scripts/dependency-requirements.exs --lanes mix.exs)"
work="$(mktemp -d)"
cp mix.lock "$work/mix.lock"
restore_lock() {
  cp "$work/mix.lock" mix.lock
  rm -rf "$work"
}
trap restore_lock EXIT

for label in exact-floors latest-compatible; do
  row="$(jq -cer --arg label "$label" '.[] | select(.label == $label)' <<< "$lanes")"
  lockfile="$(jq -er .lockfile <<< "$row")"
  echo "Checking $lockfile"
  (
    ASH_REPLICANT_ASH_VERSION="$(jq -er .ash_selector <<< "$row")"
    ASH_REPLICANT_REPLICANT_VERSION="$(jq -er .replicant_selector <<< "$row")"
    ASH_REPLICANT_ONETIME_VERSION="$(jq -er .onetime_selector <<< "$row")"
    export ASH_REPLICANT_ASH_VERSION ASH_REPLICANT_REPLICANT_VERSION ASH_REPLICANT_ONETIME_VERSION

    export MIX_DEPS_PATH="$work/$label/deps" MIX_BUILD_ROOT="$work/$label/build"
    cp "$lockfile" mix.lock
    mix deps.get --check-locked
    for prefix in ash replicant onetime; do
      package="$prefix"
      [[ "$prefix" != onetime ]] || package=ash_onetime
      requirement="$(jq -er --arg key "${prefix}_requirement" '.[$key]' <<< "$row")"
      scripts/assert-dependency-version.sh "$package" "$requirement"
    done
    mix deps.compile --include-children mix_audit
    scripts/assert-release-contract.sh --lock
    mix deps.audit
  )
done
restore_lock
trap - EXIT

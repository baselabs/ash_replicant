#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

# bump-version NEW_VERSION updates the package version and stamps the changelog.
#
# Dependency requirements and locks stay unchanged.
# Next steps use AGENTS.md's CI-only Build and test route: qualify a topic
# commit, then give the landing tool a fresh SHA never pushed to kci beforehand.
# Infra dispatches Publish to Hex with the landed release_commit. The workflow
# uses the retained qualification archives. After read-back, infra tags the
# release commit and creates the GitHub release from the served archives.
set -euo pipefail

new_version="${1:?usage: bump-version.sh NEW_VERSION [--check] (e.g. 1.2.0)}"
[[ "$#" -eq 1 || ( "$#" -eq 2 && "$2" == --check ) ]] || exit 2
check=false
[[ "${2:-}" != --check ]] || check=true

[[ "$new_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "bump-version: '$new_version' is not X.Y.Z" >&2
  exit 2
}

cd "$(dirname "$0")/.."

current="$(sed -n 's/^  @version "\(.*\)"$/\1/p' mix.exs)"
[[ -n "$current" ]] || { echo "bump-version: could not read @version from mix.exs" >&2; exit 1; }
[[ "$new_version" != "$current" ]] || { echo "bump-version: already at $current" >&2; exit 1; }

today="$(date +%Y-%m-%d)"
replace_once() {
  local file="$1" old="$2"
  local count
  count="$(grep -cF "$old" "$file")" || [[ $? -eq 1 ]]
  [[ "$count" -eq 1 ]] || {
    echo "bump-version: anchor in $file is not unique (found $count): $old" >&2
    exit 1
  }
  python3 - "$file" "$old" "$3" "$check" <<'EOF'
import sys
path, old, new, check = sys.argv[1:]
source = open(path).read()
assert source.count(old) == 1
if check != "true":
    open(path, "w").write(source.replace(old, new))
EOF
}

replace_once mix.exs "@version \"$current\"" "@version \"$new_version\""
# Fold [Unreleased] into the dated version AND seed the next [Unreleased] on
# top in the same move — a fold without the fresh section leaves the next
# change recording nowhere (1.6.0 shipped with the section added by hand;
# the routine now owns it).
replace_once CHANGELOG.md "## [Unreleased]" "## [Unreleased]

## [$new_version] - $today"
# Bind the CHANGELOG link references: the [Unreleased] compare base moves to the
# new tag and the new version gains its tree link ahead of its predecessor's.
replace_once CHANGELOG.md "compare/baselabs_ash_replicant-v$current...HEAD" "compare/baselabs_ash_replicant-v$new_version...HEAD"
replace_once CHANGELOG.md "[$current]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v$current" \
  "[$new_version]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v$new_version
[$current]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v$current"

echo "bump-version: $current -> $new_version"
if [[ "$check" == true ]]; then
  echo 'bump-version: anchors PASS (no files changed)'
  exit 0
fi
echo 'bump-version: next: commit with named paths; use AGENTS.md, Build and test (CI only).'
echo 'bump-version: the landing tool alone moves main; its head must never have been pushed to kci.'
echo 'bump-version: send infra the landed release_commit, version, and qualification run.'
echo 'bump-version: retry after approval with the same qualified package and docs.'
echo "bump-version: infra tags baselabs_ash_replicant-v$new_version and creates the GitHub release."

<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# 3. Release evidence must prove each execution substrate

Date: 2026-08-13

## Status

Accepted for the 1.0.0 release line.

## Context

The checkpoint policy test mixed three database-free resource-introspection
cases with six database enforcement cases under `AshReplicant.DataCase`.
`mix test --exclude integration` therefore started a sandbox owner for an
unstarted Repo and failed before the pure assertions ran.

The previous CI job had the inverse quiet-failure risk: one live job rejected an
`excluded` count, but it did not prove that integration files were discovered,
did not reject skipped tests, did not check migration drift, and built package
evidence under the same environment-dependent Ash selector used for
compatibility testing.

## Decision

Release evidence is separated by what it proves:

1. The no-database job has no PostgreSQL service and no
   `ASH_REPLICANT_TEST_URL`. Pure tests use `ExUnit.Case`; `DataCase` remains
   strict and always owns a live sandbox. A same-VM start-attempt marker and
   after-suite assertion prove that `AshReplicant.TestRepo` was never started.
2. The live compatibility jobs start PostgreSQL with logical replication,
   create and migrate the isolated test database, and exercise the exact Ash
   floor, the checked-in lock, and the reviewed latest-compatible lock. They
   run the full suite and run `test/integration/` explicitly. Newest-release
   queries and fresh upstream resolution belong to the separate daily or
   dispatched drift report, which supplies no qualification verdict.
3. `scripts/run-structural-tests.sh` captures raw ExUnit output without
   publishing it, rejects uncontrolled process errors, and exposes only the
   value-free structural result. `scripts/assert-exunit-output.sh` requires
   exactly one positive result: failures, skips, invalid cases, zero tests, and
   a later clean-looking summary all fail. Exclusions require the explicit
   `--allow-excluded` mode used only by the database-free run. Checked-in
   negative tests exercise assertion failures and background-process crashes
   and prove that their values are not printed.
4. Migration drift is checked against both configured domains,
   `AshReplicant.Test.Domain` and `AshReplicant.Test.HistoryDomain`. The command
   preloads `AshPostgres.CustomIndex` because AshPostgres decodes snapshot keys
   as existing atoms; after that preload, unchanged snapshots pass and a
   resource-only attribute mutation raises pending-codegen failure.
5. Every job compiles with warnings as errors before any `mix run` checker can
   reuse compiled code. Every job asserts the running Elixir/OTP identity.
   `scripts/with-release-runtime.sh` gives local commands the same coherent
   Elixir/OTP path. Third-party Actions and the PostgreSQL integration image are
   pinned to immutable digests.
6. `scripts/assert-release-contract.sh` loads the workflows through the same
   YAML decoding model GitHub Actions consumes. It traverses every semantic
   `uses` key, requires immutable third-party Action revisions, requires each
   release command as an independently executable step, and binds the exact
   compatibility matrix selector to one contiguous resolve/unlock/assert block.
   Published runtime statements must live visibly in dedicated Markdown
   sections; comments, code fences, and additive contradictions do not count.
   Independent mutation cases cover every required command and each matrix,
   documentation, and Action-pinning decision.
7. The shared Hex action builds and inspects selector-free package and docs
   archives. It checks every packaged file and public dependency requirement
   against the committed declaration and compiles the unpacked package with a
   locked consumer. The product's fresh consumer runs against that same tarball.

8. `scripts/run-mutation-gates.py` proves the fail-closed data-boundary
   guards are observed by the no-database focused tests. Each matrix cell
   removes exactly one production guard, removes one sibling call site of a
   shared guard, or moves one notifier guard after its first effect — across
   the nine SEC01 families (tenant absence, tenant reassignment, replica
   identity, sensitive type shape, sink-action
   multitenancy bypass, dynamic destination participants, notifier load
   drift, snapshot fingerprint collisions, append identity) in an isolated
   `mktemp` copy of the tracked working tree, and requires the named focused
   selector to fail with the cell's property-specific fingerprint — never
   merely its test name. Dependencies are copied (never symlinked) and made
   read-only; every child process runs in its own session with
   `ASH_REPLICANT_TEST_URL`, `MIX_BUILD_ROOT`, `MIX_BUILD_PATH`, and
   `MIX_DEPS_PATH` deleted and the green baseline asserts zero `TestRepo`
   start attempts; SIGINT/SIGTERM teardown kills and confirms the active
   child process group before scratch cleanup; build identity is proven by strictly
   increasing source stamps plus BEAM digests (the mutant's differs from
   pristine, the restoration returns to it exactly), with `File.read!`
   source-pin cells declaring that observation mode instead. The runner's
   output is structural and value-free; its sentinel self-test drives every
   failure class (missing/duplicate anchor, duplicate cell id, inert
   replacement, stale build, restoration drift, baseline failure, vacuous
   mutant, wrong red, regressed green control, interrupt/termination with a
   live child, timeout with a live descendant, manifest error, internal error)
   and fails if an injected value-shaped
   sentinel from child output ever reaches the runner's own output. The
   matrix runs once in the no-database job and is pinned by the release
   contract. It fetches the PR base SHA or `main` and scopes the candidate diff
   with `--diff-base FETCH_HEAD`; an unavailable base or an evidence-machinery
   change runs the full matrix. The compatibility matrices keep running the
   focused tests on their own dependency builds without repeating the mutations.

The proof jobs live in `.github/workflows/qualification.yml`, callable only
through `workflow_call`. `.github/workflows/ci.yml` calls them only for
`kci/**` pushes, without path or tag filters. The BEAM-equipped `postgres-lanes`
job derives the expected inventory and exposes it through the reusable workflow's
`checks` output. Its final, runtime-free `qualified` job reads that output as
`EXPECTED_CHECKS` and compares it with every job of the run, requiring one completed
successful execution per expected check plus a successful reusable-workflow result.
`main` moves only on that commit's `qualified` check. Pushes to `main`, tags,
and releases start nothing. No workflow executes repository code from a pull request.
All executable jobs use GitHub-hosted `ubuntu-24.04` runners.

Every new gate needs a red-capable probe against the exact checked-in command or
script used by CI. A separately implemented “test of the idea” is not evidence
for the production gate.

## Docs presence and provenance

Qualification renders the docs once with locked dependencies and warnings as
errors. The shared Hex action stamps the archive's root `release.json` with
`package`, `version` and the qualification commit. Publication uses the
qualified bytes for that commit. Matching package bytes alone cannot identify
the docs source because ExDoc renders unpackaged inputs such as
`CONTRIBUTING.md` and uses dependencies selected by the checkout lock.

Read-back requires the registry's package and docs archives to equal the
qualified archives byte for byte. It validates `index.html` and the exact
release commit in `release.json` and retains both archives with their checksums
in `release-assets`. Infra creates the package-scoped tag at the commit named
in the served docs and generates release notes from the packaged changelog.

## Consequences

- No-database and live-database failures are independently attributable.
- Removing an integration tag, deleting the integration suite, skipping cases,
  or producing zero tests cannot yield a green workflow.
- Compatibility selectors cannot contaminate selector-free package evidence.
- Migration drift is caught before a release even when runtime migrations still
  apply successfully.
- CI performs more than one test invocation, intentionally: the full suite
  proves composition, while the explicit directory run proves discovery.

## Evidence

- Test split: `test/ash_replicant/checkpoint_policy_test.exs` and
  `test/integration/checkpoint_policy_test.exs`.
- Gate implementations: `.github/workflows/qualification.yml`,
  `.github/workflows/ci.yml`,
  `scripts/qualify.py`, `scripts/qualification-jobs.json`,
  `scripts/run-structural-tests.sh`, `scripts/assert-exunit-output.sh`,
  `scripts/assert-dependency-version.sh`, and
  `scripts/assert-release-contract.sh` with its decoded-YAML validator and
  mutation battery.
- Local red probes: DataCase/no-Repo, missing integration tag, fabricated ExUnit
  results, assertion and background-process failures, nonmatching dependency
  requirements, workflow mutations, stale runtime documentation, and
  migration-resource drift.
- Guard-mutation gates: `scripts/run-mutation-gates.py` (the per-guard/per-path
  matrix, its isolation and build-identity machinery, and the sentinel
  self-test), wired as the no-database job's final step and pinned by
  `scripts/assert_release_contract.exs` / `scripts/test_release_contract.exs`.

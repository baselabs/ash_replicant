<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Check covering parity with Python's standard library. Qualification scopes
  Mix settings to covering steps and the pinned Hex installer.

### Fixed

- Disable the Mix build lock in CI to prevent intermittent hangs
  with the pinned Elixir version.

### Security

- Require Ash `>= 3.39.0 and < 4.0.0-0` for runtime policy and atomic bulk
  action authorization fixes (EEF-CVE-2026-126333, EEF-CVE-2026-135701, and
  EEF-CVE-2026-137159). Consumers locked below 3.39.0 must update Ash.
  The current, exact-floors, and latest-compatible locks move to Ash 3.39.0.

## [5.0.0] - 2026-12-02

### Changed

- **Breaking:** Require Replicant `>= 4.0.0 and < 5.0.0-0`. Replicant rejects
  unknown and duplicate keys in its nested start settings. AshReplicant
  forwards `go_forward_only:` as a boolean and keeps accepting `nil` and
  `:disabled` as false. See the
  [upgrade guide](documentation/how-to/upgrade.md#upgrade-to-50).

## [4.1.0] - 2026-12-02

### Added

- Accept `origin: :any | :none` in pipeline configuration. Activation and preflight
  refuse pgoutput local-only filtering on PostgreSQL 15 with `:origin_unsupported`.

### Changed

- Require Replicant 3.1.0 or later in the 3.x line.
- Bind checkpoint contracts to the effective replication origin policy. Changing it
  requires a [cutover](documentation/how-to/upgrade.md#change-the-replication-origin-mode).

## [4.0.0] - 2026-12-02

### Added

- Forward `receive_timeout` to Replicant. Set a timeout in milliseconds to recover
  from a silent replication stream. The watchdog defaults to `:infinity` (off).

### Changed

- Require Replicant 3.x. `max_inflight_lag` now budgets queued replication payload and
  separately bounds retained transaction and batch payload. Intake pauses at the budget
  and resumes as the queue drains. Review the
  [Replicant 3.0 upgrade notes](https://hexdocs.pm/replicant/3.0.0/upgrade.html#migrate-backpressure-alerts)
  before migrating alert handlers, including handlers for the disconnected event.

### Fixed

- Defer an unbound checkpoint verdict until the pipeline's first checkpoint bind commits.
  A checkpoint that becomes unbound after that commit still counts as a census fault.

## [3.0.1] - 2026-12-01

### Changed

- Reorganize the documentation into tutorials, topics, how-to guides, and the
  generated resource DSL reference.

## [3.0.0] - 2026-12-01

### Breaking

- Start options and `use AshReplicant.Sink` / `use AshReplicant.Pipeline` options are
  admitted through declared Spark option schemas. Unknown, duplicate and malformed keys
  are refused (`{:error, :config_invalid}` at start, `ArgumentError` at compile time)
  where 2.x dropped or collapsed them. Remove unknown and duplicated keys before upgrading.
- A missing `:sink` or `:otp_app` in `use AshReplicant.Pipeline` raises a value-free
  `ArgumentError` naming the key instead of `KeyError`.
- Coverage preflight refuses a scalar source column mapped to an array attribute and an
  array source column mapped to a scalar attribute. Align the shapes before upgrading.
- `mix ash_replicant.upgrade` renders the checkpoint snapshot through AshPostgres, so the
  compiled checkpoint resource must belong to one of the selected Repo's configured domains.
- Activation refuses a non-global context-multitenant target for tenantless truncate and
  append-frontier SQL.

### Changed

- Run Ash-style `mix check` in Quick and qualification, including Spark formatter
  verification, Sobelow, documentation validation, and REUSE linting. Ship the
  SPDX MIT license text and the package's license annotations.

### Fixed

- Report invalid global resource changes at their Ash DSL section.
- Run destination SQL against the admitted dynamic Repo instance.
- Resolve destination tables without a declared schema through the Repo search path.
  Global context targets use the Repo search path. Activation refuses non-global
  context targets for tenantless truncate and append-frontier SQL.
- Resolve stored attribute tenant discriminators with Ash before snapshot retirement.
- Preflight context AshOnetime stores using the protected resource's Ash tenant conversion.
- Honor the AshPostgres Repo transaction hook for destination and checkpoint operations.
- Refuse scalar-to-array and array-to-scalar source coverage mismatches during preflight.
- Validate the same Replicant options in startup and doctor. Explicit nil disables batch
  delivery and go-forward mode. Doctor handles nil connection parameters.
- Bulk-upsert eligible AshCloak snapshot rows with Ash encryption and preserve unchanged TOAST.
- Suppress logs and Ecto query events for AshReplicant's own raw destination SQL.
  Ash action queries rely on the host Repo's `default_options/1`. AshOnetime 1.5.0
  direct SQL can still emit query parameters in Ecto telemetry. See
  [diagnostic data protection](documentation/topics/resources/tenancy-and-sensitive-data.md#keep-diagnostics-free-of-row-values).
- Refuse unknown, duplicate, and malformed configuration options with value-free diagnostics.
  Evaluate runtime sink configuration when the sink reads it and validate it against the same schema.
- Report malformed `:recovery_horizon` shapes as a value-free `ArgumentError` naming
  the option. Unsupported units and excessive durations retain their specific diagnostics.
- Report missing pipeline macro options as a value-free `ArgumentError` naming
  the missing key.
- Generate upgrade checkpoint snapshots with AshPostgres and accept omitted load defaults.
- Reject plain Ecto Repo declarations during installation even if an AshPostgres Repo
  with the same module name is already loaded.

## [2.1.0] - 2026-11-29

### Added

- Run covering tests on work-branch pushes against the pinned PostgreSQL engine.

### Changed

- Require Replicant `>= 2.1.0 and < 3.0.0-0`. All three dependency locks use 2.1.0.

### Fixed

- Use Replicant's PostgreSQL support check for activation, reconnect, preflight, and
  doctor. Sources outside PostgreSQL 15–19 fail with `:source_release_unsupported`
  before the adapter queries identity or decoder catalogs or provisions a slot.

## [2.0.0] - 2026-11-28

### Changed

- **Breaking:** Require Replicant `>= 2.0.0 and < 3.0.0-0`.

### Removed

- **Breaking:** Removed the `wal2json` decoder and its `tables:`,
  `allow_keyless_tables:`, and `schema_check_interval:` options. A stored
  checkpoint contract for that decoder refuses to resume. See the
  [cutover guide](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0027-postgresql-server-support.md#migrating-from-wal2json).
- **Breaking:** PostgreSQL sources below 15 are refused at activation and
  by doctor. Sources 15–19 support pgoutput and pglogical. AshPostgres
  destinations support PostgreSQL 16–18.

## [1.7.0] - 2026-11-26

### Added

- Qualify PostgreSQL 15–19 sources with pgoutput and pglogical, including a
  PostgreSQL 19 source against the PostgreSQL 18 platform engine. AshPostgres
  destinations support PostgreSQL 16–18.

### Changed

- Doctor treats PostgreSQL 19.x sources as tested. PostgreSQL 20 and newer
  receive an advisory warning, and the per-decoder admission floors stay enforced.

### Deprecated

- PostgreSQL sources below 15 and `decoder: :wal2json` are scheduled for removal
  in 2.0. The existing 9.6 and 12 decoder-source tests remain in 1.x.
  [ADR-0027](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0027-postgresql-server-support.md).

## [1.6.5] - 2026-11-24

### Changed

- Build the inspected Hex package and docs in qualification and use the shared
  publication action to upload and verify those exact archives. Run the live
  fresh-consumer smoke against the qualified package and use package-scoped
  release tags.

- Refresh the shared toolchain reader's installed-version probes; CI keeps its
  existing runtime declarations and verifies the new reader checksum.

- Declare public dependency requirements once in `mix.exs`; derive CI lanes,
  drift checks, package assertions, runtime diagnosis, and checker expectations
  from those declarations. Check documented ranges against the same source.

- Require Postgrex `~> 0.23` and Replicant `>= 1.6.0 and < 2.0.0-0`.
  Move the current, exact-floor, and latest-compatible locks to Postgrex 0.23.0
  and Replicant 1.6.0; align runtime diagnosis, dependency lanes, and consumer
  qualification with that supported foundation.

- Refuse publication without exactly one nonempty changelog section for the release.
  Retain release notes from the verified served package with its published commit and
  the served package and docs digests in the release assets.
  The publication check and asset retention share one section parser.
  Publication also checks the built archive for changelog entries above its version.

- Read CI, release, drift-report, and checkout runtime versions only through the shared
  toolchain reader. Install its exact outputs through one BEAM action, verify the Elixir
  OTP build suffix and full OTP version, and guard the reader's bytes and executable mode.

- Run CI's dependency-range, consumer, performance, drift-report, and decoder-destination
  checks on the checked BaseLabs PostgreSQL engine. Declare all other supported majors
  once, including the previously missing PostgreSQL 15 compatibility lane. One reader
  generates matrices and qualification checks, and one action owns password-authenticated
  startup, TCP readiness, logs, and removal of every disposable database container.
- Build plugin sources only from declared base digests, with explicit supported-major
  branches, exact server headers, and full source commits, including wal2json 2.4.
  Tests verify the live server's declared major and preserve password-bearing URLs.

### Fixed

- Pass the generated qualification inventory from the lane job to the runtime-free
  verdict job. Refuse missing or invalid inventory and identify failed input or
  Actions reads without exposing response values.

- Retry transient public PostgreSQL registry reads before checking and pulling
  the pinned engine digest.

- Set the publish and drift-report timeouts from their first green runs (5 and 24
  minutes), following infra's measured timeout rule; the release contract pins both.
  Verifying the published package keeps its 90-minute bound until its first green run.
- Audit the fresh consumer's resolved lock from the repository, where `mix_audit`
  is declared; the post-publish check had invoked a task the consumer did not declare.
  Qualification now runs the full tarball consumer against its own PostgreSQL before
  publication, including compilation, docs, migrations, and the live CDC smoke.

### Security

- Require Ash `>= 3.38.1 and < 4.0.0-0` for the fixes for
  EEF-CVE-2026-120299 (GHSA-rwmx-99mc-qr2x) and EEF-CVE-2026-124283
  (GHSA-m5v6-3qwf-6w9r). Consumers locked below 3.38.1 must update Ash.
  The current and exact-floors locks move from Ash 3.37.3 to 3.38.1, and
  the latest-compatible lock moves from 3.37.7 to 3.38.1.

- Require DBConnection `>= 2.10.3 and < 3.0.0-0` for
  EEF-CVE-2026-133555 (GHSA-gmmq-fw75-wq46). The package rejects consumer
  resolutions that keep a vulnerable version. All three locks move from
  2.10.2 to 2.10.3.

## [1.6.4] - 2026-11-20

### Changed

- Start a library application that supervises the node-local lease registry and the
  pipeline lifetime guards; hosts configure nothing. `AshReplicant.PipelineOwner.child_spec/1`
  now declares `shutdown: :infinity`, so a host supervisor waits for admitted database work to
  drain instead of killing the owner after 5 seconds. A host that needs a bounded shutdown
  overrides it with `Supervisor.child_spec({AshReplicant.PipelineOwner, opts}, shutdown: ms)`,
  accepting that the owner may then be killed before its drain and terminal record finish.

- Preserve command failures throughout CI with a workflow-wide bash default and strict shell
  scripts. Capture package scans, listings, repository status and release anchors before
  comparison; distinguish grep errors from no matches and run package inspection with pipefail.

- Resume held or interrupted Hex publication on a second dispatch when the inspected package
  matches the served package and the release is not retired. Keep readable served docs;
  upload docs only on HTTP 404 with `has_docs: false`. Refuse a 404 when metadata advertises
  docs, malformed archives and lookup errors.
  Follow infra's release rule: never replace or compare served docs. Hex permits republishing,
  but replacing docs would bind the version to a different docs commit than infra's tag;
  comparing a rebuild could refuse a held release whose package bytes match.
- Render docs once with locked ExDoc 0.40.4, HTML and Markdown only, retaining the deterministic
  Hex archive builder and inspection of every rendered file. Add top-level `release.json`
  with exactly the package, version and full dispatched commit after rendering. Keyless
  read-back validates the served archive and provenance against fetched default-branch history,
  accepting the dispatched commit or an ancestor and refusing missing provenance or history.
  Report that published commit for infra's tag; retain the SERVED docs bytes and their checksum
  in `release-assets` for the permanent GitHub release. Keep the published-package consumer
  outside the publish environment, the CI-only covering-test and landing route, and the
  immutable published-package digest ledger.

- Run Erlang/OTP 29.0.5, the same exact runtime as Replicant, whose example
  image exists for Elixir 1.20.3 only on that OTP patch.
- Refresh the reviewed latest-compatible lock to Ash 3.37.7. The entry is Hex's registry
  record; CI verifies both checksums when it fetches.
- Move newest-release checks out of qualification into a daily or dispatched,
  default-branch-only drift report. It compares five upstream releases with
  the compatibility lock, resolves fresh, reports all version changes, audits,
  compiles, and runs the live PostgreSQL suite without deciding qualification.
  Mutation-test its read-only, secret-free, cache-free contract and keep the
  `qualified` verdict's check name solely in its job id.

### Fixed

- `stop_supervised/1` returns only after every admitted database operation has
  finished. Read callbacks and the census now hold the slot's shared lease, which
  stop drains, as mutations do, and stop joins the pipeline owner, so
  its terminal write and census teardown complete before destination ownership
  returns to the caller. The stop fact is written through the generation's
  admitted destination, not the stopping caller's repo binding.

- Prevent busy streams from starving the invariant census with fair, node-local shared
  operation leases and exclusive lifecycle drain. Queued lifecycle requests bar later
  operations; release and monitored process death wake waiters directly.
- Drain admitted database work during graceful owner and application shutdown. Enforce hard
  census deadlines and close worker and transport lifetimes after forced owner or guard loss.
  Preserve the final terminal cause after late admitted checkpoint writes, while graceful
  host-tree teardown keeps its no-tombstone contract.
- Make database drain tests select the actual census worker and acknowledge transaction
  release before joining shutdown. Released callbacks, consumer leases, and upgrade work
  join completion under ExUnit's existing test deadline.
- Set CI timeouts from each job's slowest green run on this branch, following
  infra's measured timeout rule. Publish records that it has no green run yet.
  Read exact runtime versions only from `.tool-versions` and refuse mismatches
  after every install.
- Qualify commits only through `kci/**`; remove pull-request execution and pass
  matrix inputs into shell scripts through step environments.
- Authenticate every GitHub REST lookup through `gh api` with a step-scoped
  job token. Release guards distinguish HTTP 404 absence from lookup failures,
  run their real-service self-tests once per qualification, and mutation-test
  token placement and refusal controls.
- Treat release-checker fixtures as recorded data, with an explicit lock-path
  input and no Elixir project or historical Ash advisory ignores. Preserve the
  recorded lock bytes and the upgrade consumer's reasoned Cloak exception.
- Read dependency versions directly from locks, including inert checker inputs,
  and require the upgrade fixture's database URL at repo initialization so
  metadata-only dependency audits remain database-free.
- Report checked-out source locations for uncontrolled test-process errors
  without exposing messages or stack-frame arguments. Source-like message text
  cannot emit arbitrary line values; locations must exist in checked-out source.
- Bound every CI job by its measured green duration, disable persisted checkout
  credentials, and fetch only committed dependency locks. Exact-floor and
  latest-compatible cells carry separate reviewed locks; newest-release
  assertions run only in the drift report.
- Audit the materialized upgrade fixture with both feeds in CI. Its fetch
  refuses lock changes.
- Refuse publishing outside `main`, creating a new Hex package name, or reusing
  a local tag, remote tag, or GitHub release. Anonymous package
  existence and held-version identity are rechecked through Hex's API before upload;
  failed or unexpected lookups refuse publication.
- Build and inspect package and docs archives without a key, then upload those
  exact bytes through Hex 2.7.0's API from the runner's temporary directory,
  without loading the Mix project. Read both
  archives before uploading either; only the upload step receives the key.
  Qualify the archive guards against real docs, altered archives, and live Hex.
- Remove the temporary workflow procedure for unlocked upstream resolution and
  its stale documentation. Qualification keeps the reviewed locks;
  upstream-resolution workflows belong only in the separate drift report.

- Run qualification only for `kci/**` candidate pushes, with a strict `qualified`
  verdict that requires all ten proof checks. Pull requests run the same proofs
  under separate review check names, and every job uses GitHub-hosted
  `ubuntu-24.04` runners. Pushes to `main`, tags, and releases start no CI run.

- Install the exact Elixir and Erlang/OTP releases `.tool-versions` pins in
  qualification and publishing, with strict version resolution. The release
  contract refuses a workflow whose runtime differs from `.tool-versions`, and
  the release wrapper checks the full OTP release, not only its major.

- Stop caching CI dependencies and builds. Each `kci/<sha>` run has a new
  scope, so candidates cannot reuse one another's caches. A cache written on
  `main` would be restorable by candidates.

- Publish only through the owner-dispatched `Publish to Hex` workflow on a
  GitHub-hosted runner, with the key only in the protected `publish`
  environment and passed only to the publish step. Remove
  `scripts/publish-release.sh`.

- Print the failing release contract or self-test assertion before reporting
  failure.

- `mix ash_replicant.upgrade` writes the checkpoint resource snapshot that the
  host's own `mix ash.codegen` writes. Each attribute now carries `precision`
  and `scale`, and the keys are sorted. The hash follows the host's
  AshPostgres: 2.16 and later hash the encoded snapshot, and earlier versions
  hash the inspected resource snapshot. Before this change, the task wrote the
  pre-2.16 hash under AshPostgres 2.16. A snapshot is current when AshPostgres
  would load it as that file: the hash, which AshPostgres never reads, may come
  from either algorithm, and keys AshPostgres fills in on load may be absent.
  Before this change, a rerun refused a current snapshot that `mix ash.codegen`
  wrote, or that was written before the host upgraded AshPostgres. The task's
  test now compares against a real generator run.

- Tests no longer leak the TestRepo sandbox mode between modules. The mode
  belongs to the whole pool, and two integration modules switched it to
  `:auto` without switching it back. ExUnit orders modules by seed, so on some
  seeds StatusLifecycleTest ran after them: the halting owner's durable
  tombstone write then found no checkpoint row and skipped, and the test took
  a branch whose own sandbox checkout could never match, failing on one
  PostgreSQL leg at a time. Every switch now goes through
  `AshReplicant.Test.PG.auto_sandbox!/0`, which registers the restore with the
  switch, and a test refuses any other `Sandbox.mode` call under `test/`.
  StatusLifecycleTest now requires the durable write's failure event, which is
  the only outcome its environment allows; its halt tests also unlink the
  pipeline owner and assert it stops `:normal`, so an abnormal exit fails at a
  named assertion.

- The test formatter's FAILED line reads ExUnit's real `{kind, reason,
  stacktrace}` failures. It read a map shape ExUnit never produces, so every
  failure printed `(no repo frame)` and the line could not tell an assertion
  from a timeout. It now prints the first repo frame and the failure class:
  the kind, plus the exception module when there is one, never the reason's
  values.

- Pin the decoder-old-majors job's exact release steps, job keys, and environment; reject skipped steps, shell overrides, and BASH_ENV injection in contract self-tests.
- Collect independent prepush check results after compilation, print a pass/fail table, and exit non-zero on any failure; skip live checks whose database setup failed and allow the fresh consumer to use a separate cluster database.
- Finish independent checks after successful setup in the no-database and compatibility jobs; keep release artifacts sequential and enforce the exact step controls in the release contract.
- Reject retired releases and invalid Hex responses in the newest dependency checker; replay recorded inputs in its self-tests.
- Keep the Hex credential out of publish arguments and inspect the built package against the release file allowlist before uploading.
- Require a live database for fresh consumers from Hex and reclaim abandoned consumer databases and replication slots while preserving live runs.
- Strengthen the SCD2 notification, terminal tombstone, and decoded Decimal key witnesses; check every newest-dependency and package-allowlist requirement in the release contract.

### Security

- Lock Replicant 1.4.2 → 1.5.1 (tar sha256 `a09c0a7b…bc869`, matched against
  the Hex release API; not retired) and Telemetry 1.4.2 → 1.4.3 with it. Since
  1.5.0, Replicant's initial and incremental snapshots read only the columns in
  the publication's column list and select only the rows its row filters admit,
  so snapshot records match stream records. 1.5.1 restores
  `QueryBuilder.table_columns/0` and the six-column `table_columns_for/1` rows
  that ash_replicant's coverage census calls. The requirement stays
  `>= 1.4.0 and < 2.0.0-0`; hosts should lock 1.5.1. The newest-dependency
  gate held `main` red until this lock moved.
- Require Ash `>= 3.37.3 and < 4.0.0-0`. AshSql 0.8.6 and later need it, and
  every AshSql below 0.8.6 is retired for an Ecto query cache issue. Lock Ash
  3.37.2 → 3.37.3, AshSql 0.8.4 → 0.8.8 and Ecto 3.14.2 → 3.14.3
  (`EEF-CVE-2026-118391`, unbounded query cache growth); Spark 2.7.6 → 2.7.9,
  Igniter 0.8.4 → 0.8.5 and their tooling moved with them. Consumers locked
  below Ash 3.37.3 must update Ash.
- Require Ash `>= 3.37.2 and < 4.0.0-0`. This excludes
  `EEF-CVE-2026-96581` (a primary-key upsert ignores attribute
  multitenancy, fixed in Ash 3.37.2) and `EEF-CVE-2026-114214` (a through
  relationship loaded with a limit of 1 ignores the through path, fixed in
  Ash 3.37.1). Consumers locked below Ash 3.37.2 must update Ash.
- Lock Ash 3.34.6 → 3.37.2, AshPostgres 2.14.5 → 2.15.2 (2.14.5 is retired;
  2.15.2 fixes `EEF-CVE-2026-115627` and `EEF-CVE-2026-115635`) and AshSql
  0.8.1 → 0.8.4. The public AshPostgres requirement stays `~> 2.13`; hosts
  should lock AshPostgres 2.15.2 or later.

## [1.6.3] - 2026-10-11

### Security

- Require Ash `>= 3.34.6 and < 4.0.0-0`. This excludes
  `EEF-CVE-2026-94201` (atom-table exhaustion when filtering an atom
  attribute with `unsafe_to_atom?`, fixed in Ash 3.34.3) and
  `EEF-CVE-2026-101028` (related-resource read-policy bypass in
  `Ash.count`, `Ash.exists`, and `Ash.aggregate`, fixed in Ash 3.34.6).
- Lock Decimal 3.2.0 (from 3.1.1), clearing `EEF-CVE-2026-97853`
  (unbounded allocation in `Decimal.round/3`).

### Breaking dependency change

- Consumers locked below Ash 3.34.6 must update Ash and Spark. Ash requires
  Spark 2.7.6 or later; the public Spark requirement remains `~> 2.7.0`.

### Fixed

- `mix ash_replicant.upgrade` renders the checkpoint resource snapshot in the
  host's AshPostgres shape, so its hash matches the host's generator:
  AshPostgres 2.14 adds the `temporal` key, 2.13 has none.

### Changed

- Lock Ash 3.33.11 → 3.34.6, Spark 2.7.3 → 2.7.6, and
  AshOnetime 1.4.0 → 1.5.0, AshPostgres 2.13.1 → 2.14.5 and AshSql
  0.7.6 → 0.8.1. The public AshPostgres requirement stays `~> 2.13`. The
  test repository adds AshPostgres 2.14's ash-functions version 7
  migration (`ash_required/2` redefined in place).
  Other resolver moves: ex_ast 0.13.1 → 0.16.0, Finch 0.23.0 → 0.24.0,
  Req 0.7.4 → 0.7.5, and Sourceror 1.12.3 → 1.12.4.
- The latest-compatible CI cell unlocks the entire dependency graph and
  checks Ash, Replicant, AshOnetime, AshPostgres, and Spark against the
  newest non-retired stable Hex release within each requirement.
- Guard publish and verification with a clean tree and HEAD equal to the
  version tag. Publish clears all dependency selectors and uses the former
  repository-local upload path. Inspect package files against a
  checked-in allowlist; run the fresh-consumer check in `prepush.sh` and
  support `--from-hex VERSION` after publication.
- Exclude Cloak's AES-CTR advisory `EEF-CVE-2026-95105` from Hex audits while
  `test/cloak_cipher_guard_test.exs` enforces AES-GCM across `lib`, `config`,
  and `test/support`. Remove the exception and upgrade when a fixed release ships.

## [1.6.2] - 2026-10-03

### Changed

- Replicant lock resolved 1.4.1 → **1.4.2** (tar sha256
  `aa150113…8d56e`, verified against the Hex release API; the
  `>= 1.4.0 and < 2.0.0-0` requirement is unchanged, and the
  exact-floors CI cell keeps proving the 1.4.0 floor). The release
  carries exactly one library change — verified against the
  `v1.4.1…v1.4.2` bytes, `query_builder.ex` alone:
  `set_transaction_snapshot/1` now admits PostgreSQL 9.6's two-part
  exported-snapshot name (`"%08X-%d"`) alongside the 10+ three-part
  form, same character class, the string-literal guard intact. That
  change is consumer-facing here, not a no-impact note: under
  1.4.0/1.4.1 a `snapshot: true` pipeline on a 9.6 pglogical/wal2json
  source — inside the supported matrix (ADR-0026) — failed its
  back-fill (`:snapshot_failed`) and held `:snapshot_incomplete`,
  fail-closed, delivering nothing; it now completes. No adapter code
  changes: the snapshot machinery is decoder-invariant and no `lib/`
  code references the snapshot name — the 9.6 snapshot evidence stays
  delegated to upstream's connected leg, which 1.4.2 itself adds
  (ADR-0026's 2026-10-03 amendment records the delegation's new
  footing). The decoder lanes here (streaming, `snapshot: false`) ran
  3/3 against 1.4.2 on a cluster-hosted PostgreSQL 9.6.24 before this
  lock moved: pglogical, wal2json, and the pre-10 pgoutput refusal
  lane.

## [1.6.1] - 2026-10-02

### Fixed

- **A value-free battery red now self-classifies** (the 1.6.0 follow-up):
  the structural formatter's `FAILED:` line names the ABSENCE of a project
  frame explicitly (`(no repo frame)`) instead of printing a bare line — an
  assert failure carries the test module's frame, so the bare shape marks
  the timeout/kill class. The one occurrence of the StartLinkTest
  compatibility-runner flake (CI run 37076602983, latest-compatible cell)
  printed a bare line and its rerun destroyed the state; the next
  occurrence names its class. That test also carries a mechanism-named
  `timeout: 180_000` (this file's own slow-test precedent): ExUnit's 60s
  default ceiling sat exactly AT the test's internal 60s stop budget, so
  runner starvation accumulated past the ceiling with no behavior defect
  (the stacked-wait class run 32698769957 already named); a wedged stop is
  still caught by the 60s `Task.await` with its own message.
- `scripts/bump-version.sh` now seeds a fresh `[Unreleased]` section when
  it folds the old one into the dated version (1.6.0 shipped with the
  section added by hand; the routine owns it now — proven in a scratch
  harness, red under the fold-without-seed mutation).
- The StartLinkTest accepted-path test's stop await is unlink-receive-based:
  the stop task is unlinked (monitor kept) so an abnormal stop exit can no
  longer kill the test framelessly — four CI occurrences of the class
  (runs 37076602983 and 37099288841 among them) all printed the
  formatter's `(no repo frame)` receipt because `Task.async`'s LINK
  converts a stop crash into a link-exit with no stacktrace, and the
  180s ceiling fix could not address it. A wedged stop, an unexpected
  return, or a dying stop task now each FLUNK with their named,
  value-free message — an assert-failure the battery formatter sites by
  file:line, and whose branch line identifies the failure mode; the exit
  reason reaches the preserved local output.
- The DataCase binds a no-sandbox test's connection-ownership window to
  the test's own timeout (a `sandbox: false` checkout): the
  consumer-upgrade test's locked migration transaction holds one
  auto-mode checkout whose 120s default sanity clock sat below the test's
  600s ceiling — its expiry killed the connection and fired the `[error]`
  line the value-free battery gate counts (observed in a normal battery
  run; the observed red is this fix's red).

### Documentation

- **The full docs surface reviewed against the shipped code, file by file.**
  Updates: `docs/RECOVERY.md` gains the two rows the 1.6.0 enforcement
  introduced — a decoder/table-set contract switch
  (`{:misconfigured, :decoder_contract_incompatible}`, an explicit operator
  decision like any incompatible contract) and the below-floor source
  refusal (`{:error, :source_release_unsupported}`, synchronous at start,
  mirrored by the doctor); the README's tombstone section and the tour
  notebook's tombstone section state the attempt-observable, budgeted
  durable leg; the notebook's runnable
  `AshReplicant.Telemetry.emitted_event_names()` example carries
  `:tombstone_write_attempted` and its decoder section states the enforced
  release floors; `AGENTS.md` rule 12 carries the attempt/budget contract;
  `docs/CHARTER.md` records the 1.6.0/1.6.1 history;
  `docs/ROADMAP.md`'s F1 row records the 1.6.0 hardening;
  `docs/adr/0002` carries the Replicant 1.4.1 lock amendment (requirement
  unchanged) and marks the older 1.2.3 lock sentence as superseded;
  `CONTRIBUTING.md` gains the complete seven-step **Shipping a release**
  routine (bump → prepush → CI-green head → tag → GitHub release with the
  target PATCHed to the tag's sha → hex.publish with docs →
  `scripts/verify-release.sh`) and corrects its current-lock parenthetical.
  Reviewed with no change needed: `usage-rules.md` (current as of 1.6.0),
  ADR-0019 (delegates tombstone mechanics to the implementation), the
  performance baselines, and the historical handoffs.

## [1.6.0] - 2026-10-02

### Fixed

- **The durable tombstone leg is observable at attempt time and bounded**
  (`AshReplicant.Status`). The write now emits
  `[:ash_replicant, :status, :tombstone_write_attempted]` before any
  destination work — distinguishing a lawful skip (no checkpoint row) from a
  write that never ran — and its transaction carries its own pool and
  transaction deadline (5s), so the write's terminal state settles within
  that budget under any destination load instead of blocking the halting
  process unboundedly. The lifecycle test's receive windows are derived from
  these mechanisms (5s attempt / 10s outcome), replacing the third widened
  blank window (5 → 20 → 60s).
- **Decoder release floors are enforced at activation, not doctor-only**
  (ADR-0026 amended). The census probes the release first on a statement
  every connectable release can answer and refuses below-floor configs with
  the named `{:error, :source_release_unsupported}` (pgoutput 12+, plugin
  decoders 9.6+) — at activation and at the reconnect re-check. A 9.4/9.5
  source no longer faults the identity probe into the unreachable/deferred
  class: the floor refusal names itself. The doctor's `:source_release`
  check mirrors the verdict (below-floor fails, siblings skip with that
  reason). The floor map's one home is `AshReplicant.SourceSet` (the
  doctor and the pipeline's required-key table derive from it; a
  compile-time gate reds on desync).
- **A decoder/table-set switch halts under its own name**: the census now
  reports `{:misconfigured, :decoder_contract_incompatible}` for
  `{:incompatible, :decoder}` contract drift instead of folding it into
  `:publication_contract_incompatible` (which stays the publication-shape
  reason).
- **The session-identity guard compares the publication view
  order-insensitively** (`AshReplicant.Sink.Impl`): a multi-publication
  host whose transport reports a different list order than the declared one
  no longer fails with `:source_identity_mismatch`.

### Added

- The decoder-fact home on `AshReplicant.SourceSet`: `table_set_keys/0`,
  `decoders/0`, `release_floors/0`, and `check_release_floor/2` (`@decoders`
  is derived from `@table_set_keys`; the release floors are compile-time
  gated against the same key set), from which the pipeline's required-key
  validation and the doctor's release check derive.
- The one-statement release read every connectable PostgreSQL release can
  answer (`sql_release_probe/0` on the census), joined to the doctor's
  admitted statement set.
- `scripts/verify-release.sh NEW_VERSION TAG` — the post-publish public-state
  gate: hex.pm serves the version with a checksum equal to a fresh build from
  the released tree, the release reports `has_docs: true` and hexdocs answers
  200, and the GitHub release's `target_commitish` equals the tag's commit
  sha. Part of the shipping routine (a publish command proves nothing about
  what the services then serve).

### Changed

- Replicant lock resolved 1.4.0 → **1.4.1** (tar sha256
  `bea4af25…76adde6`; the `>= 1.4.0 and < 2.0.0-0` requirement is
  unchanged). Every consumer-facing delta of that patch release verified
  against its bytes with no impact on this adapter:
  - REPLICA IDENTITY FULL column key flags are now uniform across decoders —
    no code path here derives identity, upsert keys, or tenant attribution
    from message column flags (the one `change.columns` reader maps names
    only; keys come from the catalog census, tenancy from record values);
  - wal2json JSON numbers now halt `:decode_failure` — unreachable here
    (`numeric-data-types-as-string` is transport-mandatory at connect) and no
    hand-built wal2json payload exists in the suite;
  - the wal2json schema guard no longer stacks timers across reconnects — no
    test here asserts guard tick timing (the option appears only in
    forwarding assertions);
  - NULL columns ride wal2json inserts as in-array nulls — no sink action.
  The old-major lane substrate's wal2json pin is relabeled to what it always
  built (the `wal2json_2_6` tag @ `75629c2` — the same commit upstream pins
  for every pre-15 major); this repo's lane intentionally has no 15+ plugin
  server (its 15–18 cells run in-core pgoutput), so upstream's 15+ master
  pin and the PG15+ `output_plugin_libraries` GUC do not apply.

## [1.5.0] - 2026-10-01

### Added

- **All three Replicant 1.4 decoders are admitted: `:pgoutput` (default,
  unchanged), `:pglogical` (pglogical 2.x), and `:wal2json` (wal2json ≥ 2.6)
  — PostgreSQL 9.6 and 12 sources join the support matrix
  ([ADR-0026](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0026-decoder-options-passthrough-and-full-admission.md)).** The five decoder options pass through to
  `Replicant.start_link/1` unchanged, and the table-set key the decoder
  names (`publication:` / `replication_sets:` / `tables:`) feeds the
  adapter's OWN admission surfaces through one home,
  `AshReplicant.SourceSet`:
  - the source-coverage census is decoder-scoped — the pgoutput pass stays
    byte-identical; pglogical's table set is its replication sets' members
    (via Replicant's `QueryBuilder.replication_set_tables/1`), wal2json's is
    the configured `tables:`; columns, primary keys, and replica identity
    read through the framework's `*_for/1` builders plus a `VALUES`-joined
    adapter variant, every identifier validated;
  - the durable contract manifest records the decoder-scoped set — a stored
    pgoutput manifest is byte-untouched and keeps classifying `:equal`
    (upgrade-in-place); a decoder or table-set switch on an existing
    checkpoint halts `{:incompatible, :decoder}` (an explicit operator
    reset decision);
  - the doctor is decoder-aware — per-decoder release floors (pgoutput from
    PostgreSQL 12, the plugin decoders from 9.6), a release-conditional
    slot statement (`wal_status`/`safe_wal_size` are PG13+; pre-13 probes
    read NULL and the WAL-risk classifier answers `:unknown`, never a
    guess), a `:source_plugin` check that proves pglogical's extension row
    and honestly reports wal2json's presence as
    `:plugin_presence_not_provable` (no catalog row exists; the transport's
    connect probe stays the authority), and per-table privileges for the
    plugin paths;
  - live evidence per major: the `decoder-old-majors` CI cells build
    upstream's commit-pinned plugin substrate (`test/support/pg_old.dockerfile`)
    and run the decoder lanes — pglogical and wal2json mirror
    insert/update/delete through the host's own actions, tolerate the
    pre-15 empty-transaction suppression (a catalog-touching zero-change
    transaction between mirrored writes), and prove effect-once across
    stop/resume; PostgreSQL 12 additionally mirrors the pgoutput publication
    path, and 9.6 asserts the honest pre-10 pgoutput refusal. A config that
    previously carried `decoder: :pglogical` alongside a publication
    SILENTLY RAN pgoutput (the key was dropped); it now runs the decoder it
    names, under the adapter's census and contract.
- **The grammar stays the transport's.** A table-set key belonging to
  another decoder, a wal2json-only knob under pgoutput, or an unknown
  decoder atom surfaces as Replicant's own `{:error, :config_invalid}`;
  a capability the chosen decoder cannot express (`messages:` on pglogical
  — relevant because a routed sink auto-starts `messages: true`;
  `streaming:`/`failover:` off pgoutput) returns
  `{:error, :decoder_capability_unsupported}` at start. Replicant's
  connect-time decoder halts stay transport-owned: the tombstone carries
  the generic `:pipeline_terminated` and the precise reason rides
  `[:replicant, :connection, :slot_invalidated]` telemetry — documented as
  the operator's first stop.

### Changed

- **The Replicant requirement floor and lock move to 1.4.0**
  (`>= 1.4.0 and < 2.0.0-0`): the decoder option grammar this package
  forwards is only real on a 1.4 runtime, and a 1.3.x resolution would
  silently drop the forwarded options instead of validating them. On
  PostgreSQL 15+ Replicant 1.4's delivery is byte-identical to 1.3.0; its
  empty-transaction suppression (pre-15 only) and every-decoder
  dropped-column halts are transport-internal. No sink-callback,
  checkpoint, or `Replicant.Error` contract the adapter consumes changed.
- The doctor's runtime requirement literals and the exact-floors CI cell
  move with the floor (the current-lock, latest-compatible, and
  release-contract cells follow the public requirement).
- **Documentation:** the decoder contract is documented end to end — the
  admitted options and matrix (`usage-rules.md`), the decision record
  (ADR-0026, indexed; ROADMAP F1 closed), the transport-halt mapping and
  the telemetry first-stop pointer (`usage-rules.md` status section), the
  two decoder rows in `docs/RECOVERY.md`, the production-integration note
  in the tour notebook, the scope line and build log in `docs/CHARTER.md`,
  and the supported-foundation block in the README.

## [1.4.0] - 2026-09-29

### Changed

- **The Ash requirement floor rises to `>= 3.33.11 and < 4.0.0-0`** (lock
  3.33.11): every release in the advisory's affected range (`>= 2.17.15` and
  `< 3.33.11`) carries EEF-CVE-2026-93477, and the exact-floors CI cell's
  dependency audit is red against the old 3.33.4 floor — a consumer must not
  be able to resolve a vulnerable patch.
- **The Replicant requirement floor and lock move to 1.3.0**
  (`>= 1.3.0 and < 2.0.0-0`). Two reasons the floor moves with the lock:
  Replicant 1.3.0 changes the public `Replicant.lsn_from_string/1` to return
  `{:ok, lsn} | {:error, :invalid_lsn}` (a deliberate minor-shipped contract
  change recorded in its ADR-0008), and it fixes silent data corruption in
  the 1.2.x casting contract — `interval[]` columns were truncated to their
  leading integer, `money` mis-decoded under a non-C `lc_monetary` locale,
  and `timetz` lost its fractional seconds and offset — while
  multidimensional arrays of most types halted `:decode_failure` on ordinary
  data. The floor guarantees every consumer the corrected casting contract.
  No sink-implementation changes: the sink does not call the changed
  functions, and the halt-taxonomy refinements flow through the value-free
  boundary unchanged (a backfill connection fault is now `:snapshot_failed`
  instead of consuming contention attempts; the assembler's formerly
  crashing no-window reply is a distinct internal `:snapshot_window_missing`
  that the reader's boundary delivers as `:snapshot_failed`). The only
  `lib/` change is the doctor's runtime requirement literals, which mirror
  the new floors. The two test fixtures that call `lsn_from_string/1` now
  unwrap the tuple — under the tuple shape one assertion passed vacuously
  (Elixir orders tuples above integers, so `{:ok, lsn} > checkpoint` is
  always true) and now asserts the decoded LSN.
- **The AshOnetime lock moves to 1.4.0** (requirement unchanged at
  `>= 1.3.2 and < 2.0.0-0`): 1.4.0 adds the pre-peer claim lock for
  external-effect actions (its ADR-0010) — two executes under one key can no
  longer overlap at the peer, closing the in-flight-retry double-spend
  window on `message_routes` external-effect routes; a same-key retry may
  surface `:request_in_progress` within the configured wait. The sink's
  watermark still advances only after finalized/replayed success; no
  ash_replicant code changes.
- **The optional Mint lock moves to 1.11.0** (from 1.10.1): 1.10.1 carries
  EEF-CVE-2026-91043 (HIGH — HPACK-indexed cookie fields bypass
  `max_header_list_size`), EEF-CVE-2026-92103, and EEF-CVE-2026-94194
  (response smuggling through intermediaries). The optional requirement
  (`~> 1.10 and >= 1.10.1`, `runtime: false`) already admits 1.11.0, so this
  is a lock-only move surfaced by `mix deps.audit` on 2026-09-28.
- **Documentation accuracy pass (verified against live code):**
  `usage-rules.md` documents external-route concurrent retries under
  AshOnetime ≥ 1.4.0 (`:request_in_progress` from the pre-peer claim lock —
  wait-or-retry; the watermark contract is unchanged); the tour notebook's
  compile-verifier table now lists all SEVEN verifiers
  (`ValidateSnapshotProvenance` and `ValidateAppendLog` were missing), its
  scrubbed-error examples carry the actual `reason=:atom` format, its
  "See also" no longer ships a `../replicant` sibling path, and its pinned
  outputs (`allowed_meta_keys/0`, the 15-event `emitted_event_names/0`
  inventory, `Status.classify/1`, `Error.scrub/3`) are verified byte-exact
  against the shipped code.
- **CI skips docs-only pushes** (`paths-ignore` over markdown, `docs/**`, and
  license paths). Every push that touches code, config, or the workflow file
  still runs the full battery.

### Fixed

- **A password in `ASH_REPLICANT_TEST_URL` is honored by the
  dynamic-destination test fixtures** (the URL userinfo password is now split
  correctly), so a shared, password-authenticated logical-replication server
  works for the whole live lane. `CONTRIBUTING.md` documents the shared-server
  role requirements (`LOGIN REPLICATION CREATEDB`, no superuser) and
  `AGENTS.md` documents loading the gitignored `.env`
  (`set -a; . ./.env; set +a`) before `scripts/prepush.sh`.
- **Documentation reconciliation** (findings of the 2026-09-28 alignment
  audit, all verified against live code): README's trailing "Append-log
  delivery is not exported yet" was stale — it is exported (`sink_kind/0` +
  `handle_slot_origin/2`, ADR-0018), and README's own append-log section
  already documented it; README and CONTRIBUTING said "CI pins PostgreSQL 16"
  while CI runs pinned 16/17/18 cells; CONTRIBUTING's Ash-bump note said
  `~> 3.31` (the requirement is `>= 3.33.4 and < 4.0.0-0`) and its Replicant
  selector note said "the current 1.2.3 lock" (1.2.4); usage-rules'
  operator-label enumeration omitted `:append` (nine labels) and its
  collision-window prose pinned "Replicant 1.2.2" (floor 1.2.3); usage-rules'
  "See also" no longer ships a `../replicant` sibling path to consumers;
  `AGENTS.md`'s boundary-body count said nine (ten since `handle_slot_origin/2`)
  and carried the same label omission.
- **The repository's repo-local tool state is untracked (`graphify-out/` and
  contributors' own tool directories).** The repository no longer references
  `/docs/superpowers/` or other agent-state directories as conventions (nor carries their
  `.gitignore` entries); frozen July-2026 implementation handoffs keep their
  historical mentions as records, and the release-contract package guards
  keep refusing agent-state directories inside a built package.
- **ADR reconciliation**: ADR-0021 promoted to Accepted (its bounds shipped
  in 1.0.0); ADR-0020's PostgreSQL-lane decision amended to the shipped
  PG16–18 matrix (PG15 dropped, no PG15 release shipped); ADR-0022's status
  normalized to the corpus section shape; ADR-0024 (the install generator's
  host-owned, never-guesses contract) and ADR-0025 (the doctor's read-only
  three-leg surface) record the shipped decisions that had no ADR home; the
  ADR index follows.
- **`AGENTS.md` is condensed** to the root-contract line bound with every
  critical rule's normative content preserved.

## [1.3.0] - 2026-09-22

### Changed

- **The AshOnetime requirement moves from `>= 1.1.0 and < 2.0.0-0` to
  `>= 1.3.2 and < 2.0.0-0` and the lock moves to 1.3.2** (published
  September 21, 2026), with the coherent companion floors: Ash
  `>= 3.33.4 and < 4.0.0-0`, AshPostgres `~> 2.13`, and optional Igniter
  `>= 0.8.4 and < 1.0.0-0`. AshSQL `>= 0.7.1` and Mint `>= 1.10.1` are
  transitive requirements of that floor, not new direct dependencies. The
  exact-floors CI cell pins Ash 3.33.4 and AshOnetime 1.3.2 together, and
  the selector-free metadata assertion now checks the published
  `ash_onetime` requirement alongside Ash and Replicant.
- **Consumers pin Ash's string-length counting basis in their own host
  config** — `config :ash, default_string_length_count: :codepoints`
  (README "Manual installation"): it is the basis this package's
  contracts and generated migrations are authored against. The library
  never mutates global Ash config at runtime; this repository's
  unpublished `config/` sets the same basis and additionally asserts the
  Elixir 1.20.3/OTP 29 checkout toolchain at config load (config files
  are not shipped with the package, which keeps its declared
  Elixir `~> 1.20` support window).
- **The selector-free packaging commands clear all three dependency
  selectors.** Release-artifact `mix deps.get`, the metadata assertion,
  the package-inspection `mix hex.build`, and the fresh-consumer tarball
  build previously cleared `ASH_REPLICANT_ASH_VERSION` and
  `ASH_REPLICANT_REPLICANT_VERSION` but omitted
  `ASH_REPLICANT_ONETIME_VERSION`, so an exported selector could pin the
  built package's metadata to a single version instead of publishing the
  requirement range. All four commands now clear all three; the
  release-contract self-test carries mutation probes for each clearing
  and for the asserted onetime requirement, and the package-inspection
  self-test fails when its shell extraction no longer observes the
  shipped predicate's real text.
- **The AshCloak requirement moves from `~> 0.1` to
  `>= 0.4.0 and < 1.0.0-0` and the lock moves to 0.4.0** — the security
  floor for EEF-CVE-2026-81319 (MEDIUM: unsafe deserialization of
  decrypted terms enables node DoS; aka CVE-2026-81319 /
  GHSA-rc26-mrm2-6pf9) and EEF-CVE-2026-81322 (LOW: cloaked plaintext
  leaks through a non-sensitive action argument; aka CVE-2026-81322 /
  GHSA-qp4v-vvrg-8ggx), both fixed only in ash_cloak 0.4.0 (published
  August 30, 2026). Every release below 0.4.0 is affected; the previous
  `~> 0.1` range let a consumer resolve to a vulnerable one. The library
  itself owns no decrypt path (it routes writes through the host actions,
  where AshCloak's before_action hook fires), so no code change rides
  along. The release contract now pins the ash_cloak requirement in the
  local mix contract and in the selector-free metadata assertion, each
  with a mutation probe weakening the floor back to `~> 0.1`.
- **The Replicant lock moves from 1.2.3 to 1.2.4** (published August 24,
  2026) within the unchanged `>= 1.2.3 and < 2.0.0-0` requirement; the
  release contract's selector-free lock expectation and its lock-mutation
  probes move with it, and the exact 1.2.3 floor cell keeps proving the
  declared floor. Development-only dependencies dialyxir (1.4.8) and
  ex_doc (0.40.4) also refresh; neither ships in the package.
- **Every port-1 lifecycle test in the start-link suite carries an
  explicit 180-second ceiling, and the transport-options loop is split
  into one test per option.** Each activation walks the code fingerprint
  through the serialized Erlang code server, and a saturated runner
  stretches a walk from ~150ms toward minutes: the six-case loop blew
  the 60-second default (reproduced under local full-core saturation
  with the timeout stuck in a serialized code-server call), and the
  latest-compatible CI cell starved the accepted-path stop past its
  120-second budget (run 35689545248). The split bounds a starved
  runner to one named option — the same treatment the identity contract
  took — and the ceilings bound waiting only: the start-gate outcomes
  under test are scheduler-independent. The timeout kill was also the
  source of the leaked logger error that tripped the structural
  no-error gate.
- **CI pins `ubuntu-24.04` instead of the floating `ubuntu-latest`
  label** (release contract, checker expectation, and self-test pins
  move together): GitHub migrates the label to Ubuntu 26 on October 19,
  2026, and a contract that pins action SHAs and the postgres digest
  should not ride a silently-migrating runner image. Today's
  `ubuntu-latest` resolves to 24.04, so the pin changes nothing until
  the migration would have.

## [1.2.0] - 2026-08-25

### Changed

- **The guard-mutation battery runs its cells in parallel** (`--jobs N`,
  default 4): the runner fans the deterministic selection out to N
  self-reinvoked shard children, each in its own isolated workspace, so
  sharding changes wall-clock only — every selected cell still runs and
  still RED-proves its sentinel, the parent still validates duplicate ids
  and (for the full-matrix modes) the complete cell inventory, and a
  failing shard is reported by ordinal and exit code, value-free. A
  release-slice push that previously serialized ~130 sentinels in one
  runner now divides by the shard count (the 4-vCPU CI runner and a local
  workstation alike). `--jobs 1` is the legacy path; the self-test pins
  the partition (complete, disjoint, order-stable) and both parallel
  outcomes green and red.
- **Path scoping no longer forces the FULL mutation matrix for every
  `scripts/` edit** — only the mutation runner itself is evidence
  machinery (mutation children execute `mix compile` / `mix test`
  directly; no other script's bytes can change what a sentinel observes).
  Contract/checker/wrapper script edits now select zero mutation cells;
  `config/`, `test/support/`, `.github/`, `priv/`, and the build-identity
  files keep forcing the full matrix.

### Added

- **`scripts/prepush.sh`** — one fail-fast command mirroring every
  CI-runnable gate in cheapest-first order (format, warnings-as-errors
  compile, release checkers, release contract, Credo, deps.audit, the
  no-database structural suite, Dialyzer, docs, hex.build), plus the full
  live lane (ecto create/migrate, migration drift gate, live suite) when
  `ASH_REPLICANT_TEST_URL` is set. A red push costs seconds locally
  instead of a CI round-trip.

## [1.1.0] - 2026-08-25

### Changed

- **The AshOnetime requirement moves from `~> 0.6.0` to
  `>= 1.1.0 and < 2.0.0-0` and the lock moves to 1.2.1** (with in-range
  transitive re-locks ash_sql 0.6.9 and ecto 3.14.2; Ash stays at the 3.31.3
  lock). The prior constraint excluded AshOnetime 1.x entirely, forcing
  consumers that pin AshOnetime 1.x directly into an unsatisfiable resolution
  against AshReplicant. The floor is 1.1.0, not 0.6.0, because 1.1.0's
  logical-partition store schema is the shape this package's test fixtures and
  migration content contract (`scripts/test-ash-onetime-migration-checker.sh`)
  pin — the exact-floors CI cell proves that floor. Nothing AshReplicant
  admits or inspects changed shape across the range: the
  `AshOnetime.Resource.Protection` entity is field-identical from 0.6.0
  through 1.2.1, so contract manifest digests are unchanged by the upgrade
  (0.7.0's only break — the Ash floor at 3.31.3 — is already this package's
  floor). CI now pins the 1.1.0 floor in the exact-floors cell and floats latest
  1.x in the latest-compatible cell, mirroring the Ash/Replicant legs; the
  release contract and its self-test teach the new matrix, job-env, and
  resolve-step pins plus the AshOnetime foundation lines. One
  schema consequence for hosts: AshOnetime 1.1.0 added the
  `logical_partition` column to its admission store, so a host that serves
  message routes from its own AshOnetime store installed before 1.1.0 must
  run AshOnetime's `mix ash_onetime.gen.logical_partitions` upgrade before
  serving traffic on 1.1+ (AshOnetime 1.2.0's `mix ash_onetime.doctor --live`
  catches the upgrade-without-migrating case). This repo's vendored
  test-store install migration is regenerated from the 1.2.1 renderer, and
  the full live battery runs green against the upgraded store shape.

### Fixed

- **The tombstone, horizon, and census control-plane paths bind the admitted
  dynamic repo** (cross-vendor full-range review, codex peer — CONFIRMED).
  Runtime delivery pins its data-layer context, but the O02/O03 writers
  reconstructed the static sink config (status) or passed the layer map
  unwrapped (horizon), so a host running an owned dynamic repo instance
  could read/write control state in the wrong database, miss a halt's
  durable record, or waive the `:retention_horizon_crossed` resume gate.
  The binding now has ONE home — `Destination.action_context` (the callable MODULE in the Ash
  context) and `Destination.with_repo_binding` (the admitted instance
  through the process dictionary, wrapping every destination transaction entry and control-plane
  read: delivery's eleven transaction sites, the census checkpoint read, the
  tombstone write/read legs, the digest-key witness, and the resume gate —
  which now also receives the admitted instance at activation). Red-first
  proven on a dedicated second-database dynamic instance
  (`dynamic_destination_binding_test.exs`, 4 legs).
- **A digest-key set larger than the witness envelope cap (16 versions) is
  refused at preflight** with `:config_invalid` instead of failing at bind
  as an opaque encode error (claude peer; `rebind_key_state/1` also no
  longer raises `WithClauseError` on an observation error).
- **The durable `:operator_stopped` tombstone is written after the pipeline
  is down** (claude peer): `stop_supervised/1` captures the stop fact,
  waits out the destination lease via `safe_stop`, then records — the census
  halt path's D3 ordering — so an admitted checkpoint write committing during
  the stop window can no longer erase the stop's own durable record.

## [1.0.0] - 2026-08-24

First stable release. The public API, DSL, error reasons, telemetry
events, and package contents are frozen by ADR-0023
(`test/ash_replicant/public_api_freeze_test.exs`); everything inside the
frozen inventory is internal-by-convention. Supported foundation:
Elixir 1.20.3 / OTP 29, Ash `>= 3.31.3 and < 4.0.0-0`, Replicant
`>= 1.2.3 and < 2.0.0-0`, PostgreSQL 16–18.

### Changed

- **Support matrix narrowed to PostgreSQL 16–18 (PG15 dropped)** and the
  live CI matrix extended to match: the compatibility job gains pinned
  `postgres:17` and `postgres:18` cells (current-lock dependency range
  alongside the existing three PG16 cells — dependency ranges stay
  fully covered on 16, and the version axis runs current-lock per
  major). Roadmap D6, README, CONTRIBUTING, and the Charter note are
  amended; image digests stay pinned through the release contract's
  exact matrix match.

### Added

- **Measured performance bounds (B01 / issue #16 / ADR-0021).**
  `test/integration/performance_bounds_test.exs` measures every delivery
  mode — per-transaction streaming, sink-owned batch, SCD2 versioning,
  append-log — through the real pipeline on the live substrate, and
  carries wide CI sentinel floors (~1/4 of measured steady state: they
  catch class regressions — a lost single-pass stream, an O(n²) apply,
  an unbounded materialization, lost batch amortization — never percent
  drift) plus a total-BEAM anti-blowup ceiling. With
  `ASH_REPLICANT_BENCH_RECEIPT=<path>` the same legs append the
  reproducible baseline receipt; `bench/BASELINES.md` records the
  2026-08-24 receipt (59–84 rows/s across modes, Apple-silicon laptop,
  pinned PG16 image) and the dominant-cost finding: per-change
  generation-guard re-validation, with batch amortization visible
  (throughput +~40%, statements −~25% at equal rows). Changing a
  protected bound is an ADR amendment, not a test tweak.
- **Data-plane fault recovery states documented (F02 / issue #15).** The
  batch, message, snapshot, and append fault legs already carried
  live-tested zero-net-effect proofs from their landing slices; this adds
  their recovery-state rows to `docs/RECOVERY.md` (whole-batch rollback
  and re-delivery skip; message claim replay, external-peer AshOnetime
  three-state ambiguity recovery — which requires an explicit restart —
  and the retention-window re-execution with the `:retention_horizon_crossed`
  resume refusal; v1 and incremental snapshot fault semantics; append
  origin-floor halts and crash-resume exactly-once) plus a fresh
  red-capability receipt for the one previously-unpinned guard (the
  batch whole-skip arm).
- **Path-scoped guard-mutation evidence in CI.** The no-database job's
  guard-mutation gate (ADR-0003) now runs per-push only the cells the push
  makes relevant — a diff touching a cell's guard file or its named focused
  test selects exactly those cells (a pure rename lists both paths, so a
  renamed guard file fails loudly at the stale anchor rather than silently
  selecting nothing); docs/README/CHANGELOG-only pushes select none. The
  scoping fails safe: a diff touching the evidence machinery (the runner's
  `FULL_MATRIX_PREFIXES`/`FULL_MATRIX_FILES` set) or an unusable diff base
  (first push, force push, non-push events) runs the FULL matrix, every
  `--diff-base` path still runs the runner's self-test battery first, and
  the local developer battery is unchanged (always full). Twelve runner
  self-test scenarios pin the partition in both directions (completeness:
  a changed guard file selects every cell anchored to it; the gate script
  itself forces FULL; a rename lists both paths), each proven red-capable
  by tamper.
- **Fault-recovery matrix — live proofs and documented recovery states**
  (roadmap F01 / issue #14). `test/integration/fault_recovery_test.exs`
  exercises the control-plane crash/reconnect matrix against a live
  PostgreSQL: source disconnect mid-stream (forced in-process walsender kill
  — continuation is exactly-once, the owner and generation untouched), owner
  death (the next delivery fails closed, the pipeline halts itself, the
  surfaced state is the tombstone cause, and an explicit re-activation reaps
  the dead generation and resumes with no duplication or loss), and a
  persistent checkpoint read fault injected mid-run (the connect-position
  read is fail-open by transport design, so safety rests on the delivery
  admission's locked re-read failing closed — no effect proceeds, the
  watermark is byte-identical, repair plus explicit restart recovers
  exactly-once). Each leg is red-capable: a paired mutation of its guard
  turns the test red (receipts in the F01 design note; the watermark skip's
  own proof remains the direct-LSN suite). `docs/RECOVERY.md` documents the
  full fault → surfaced state → pipeline behavior → operator action matrix
  (both owner-death windows, the absent-slot fail-closed carve-out, and the
  two telemetry/tombstone names one halt can carry), linked from the README
  status section.
- **Typed operations telemetry, part 1 — executable examples and per-key
  mutation matrix** (roadmap D3 / issue #13 / O03). `AshReplicant.Telemetry`'s
  moduledoc now ships two operator-copyable example blocks — a dependency-free
  metrics reporter (`:telemetry` + `:counters` attaching over
  `emitted_event_names/0`) and an OpenTelemetry bridge whose handler runs
  without the optional OTel dep while its mapping table stays pinned complete
  against the emitted inventory — both extracted verbatim and executed by
  `test/ash_replicant/telemetry_examples_test.exs`. The data-boundary mutation
  matrix gains the value-free telemetry family: 28 cells (one garbage-type
  mutant per typed metadata key, one lax mutant per off-type-tested key, the
  shared non-negativity clause mutants, and one removal mutant per measurement
  key), with a completeness tripwire test forcing every future telemetry key
  to ship with its mutant.
- **Recovery horizon, part 1 — declaration and activation enforcement**
  (issue #13 / O03). Sinks with claim-backed `message_routes` must declare
  `recovery_horizon: {count, unit}` (the operator's supported outage/replay
  window; normalized to seconds at compile). Activation refuses with the new
  closed reason `:retention_below_recovery_horizon` (misconfigured class)
  when any routed create's declared AshOnetime retention does not cover the
  horizon — an in-window outage would otherwise expire a standalone message's
  only dedup while its WAL is still recoverable. Route-less and `:append_log`
  sinks are exempt (append routes dedup structurally through the append
  identity); a stray horizon in either posture is a compile error.
  Classification lives in the new `AshReplicant.Horizon` — one body the
  doctor and census will delegate to.
- **Typed operations telemetry, part 2 — the recovery-horizon alert legs**
  (roadmap D3 / issue #13 / O03 / ADR-0022). Three legs because the census
  dies with the pipeline and the primary horizon scenario is halted: (1) the
  census classifies slot facts through the doctor's own probe —
  `wal_status` `lost` halts `:source_wal_lost`, `unreserved`/exhausted
  `safe_wal_size` emits the new `[:ash_replicant, :retention, :at_risk]`
  event (meta only) and continues; (2) a new **activation resume gate**
  refuses `:retention_horizon_crossed` when re-activating after a halt
  longer than the shortest claim retention while the slot still retains
  WAL — the operator reconciles instead of silently re-executing
  expired-claim standalone messages; (3) the doctor's new
  `:retention_horizon` check delegates to the same body (static
  retention-vs-horizon plus halted-duration classes; `:skipped
  :no_claim_routes` for route-less sinks, never `:pass`). The slot
  statement itself (`sql_replication_slot/0`) gained `safe_wal_size` so the
  runtime and doctor share ONE SQL home (rule 11).
- **Digest-key horizon witness** (issue #13 / O03 / ADR-0022). The
  checkpoint gains a nullable `digest_key_state` column (run
  `mix ash.codegen` after upgrading): an authenticated envelope recording
  the last-observed message-digest key set under the orthogonal
  `:ash_replicant, :horizon_provenance_keys` family (configure it — same
  `{version, key}` shape — before starting a message-routed sink). Because
  the claim stores only a hash of the versioned digest, the witness is the
  only durable bound on "a key version still backs potentially-live
  claims": it rebinds at bind and on every census-observed key-set change
  (claims mint continuously — a bind-only witness goes blind on
  long-lived connections), and removing a version within `max(route
  retention)` of the last observation containing it halts
  `:digest_key_horizon_violated`; tampered/undecodable/clock-regressed
  state fails closed as `:digest_key_state_invalid`. The README's new
  "Observability and recovery horizons" section carries the alert table
  and the operator runbook (the doctor on the operator's scheduler is the
  periodic pull channel while halted).

- **Coherent runtime status and lifecycle tombstones** (roadmap D3-status /
  issue #12 / ADR-0019). `AshReplicant.status/1` answers with the closed
  five-value contract `:healthy | :catching_up | {:halted, reason} |
  {:misconfigured, reason} | :not_started`, derived — never stored — from the
  live `PipelineOwner`'s own facts (census health, pipeline liveness), the
  node-local generation entry, the tombstone legs, and, when the repo is
  running, the durable checkpoint evidence. `AshReplicant.Status.derive/2`
  exposes the six-state generation lifecycle underneath (`:activating`,
  `:ready`, `:degraded`, `:halted`, `:stopped`, `:superseded`) with typed
  value-free evidence. Healthy requires a live owner and pipeline, an enabled
  census whose last run passed, and no in-flight snapshot — owner liveness
  alone is insufficient, and a dead or stale generation can never report
  healthy (it is the fault `{:halted, :owner_lost}`).

  When a generation ends, the party that knows the cause records a terminal
  tombstone: every error leaving a sink callback (Replicant halts the
  pipeline on any non-ok sink return, so the scrubbed reason riding the
  return is recorded at that one boundary — covering the halt funnels and
  the bind/session-identity/slot-origin error paths alike), the owner's
  census halt, and an operator stop (`:operator_stopped`). The tombstone is
  bounded (latest per slot) and value-free (closed reason atoms, a class, a
  timestamp); its durable leg lives in three new nullable checkpoint columns
  (`terminal_cause`, `terminal_class`, `terminal_at` — regenerate with
  `mix ash.codegen` and migrate), written only when the row already exists.
  Every admitted checkpoint write (bind — including the otherwise
  verify-only steady-state reconnect — and advance) clears the durable leg,
  so a stale cause cannot outlive the generation that superseded it. A halt
  while the destination is unreachable persists only the node-local leg; a
  host-tree shutdown writes no tombstone; an unexplained pipeline death
  records the generic `{:halted, :pipeline_terminated}` (Replicant discards
  halt reasons at teardown). Status/tombstone reasons never carry row,
  message, prefix, or progress-token bytes, and a foreign persisted cause
  decodes to the closed fallback `{:halted, :tombstone_unknown}` without
  minting atoms.

- **Read-only operator preflight and doctor commands** (roadmap D2).
  `mix ash_replicant.preflight --pipeline MyApp.Replicant.Pipeline` answers
  whether a pipeline may start — dependency requirements, sink configuration,
  destination admission, source reachability, PostgreSQL release, the
  connecting role's REPLICATION and per-table `SELECT` privileges, source
  identity, strict coverage, replica identity, slot shape, and the retention
  horizon — reading no checkpoint, so it is correct on a fresh install.
  `mix ash_replicant.doctor` adds the durable-state classes: checkpoint state,
  contract drift, and runtime readiness. Both resolve the generated pipeline's
  own admitted start options, and the same diagnosis is available in-process as
  `AshReplicant.preflight/1` and `AshReplicant.doctor/1`. The Mix task admits
  the generated marker from the BEAM export table before loading the named
  module, so an arbitrary module cannot execute `@on_load` or
  `start_options/0` through the read-only command.

  The commands perform **no writes**, on three independent legs: a fail-closed
  read-only statement admission (leading `SELECT` only, no separator, no write
  verb, no row lock, no session-escaping function such as `set_config` or
  `dblink*`); a probe connection opened `default_transaction_read_only=on`, so
  PostgreSQL itself refuses a write the admission missed; and a destination
  checkpoint read through its `:read` action with `authorize?: false` and no
  lock. They start only Postgrex's client runtime dependencies; they never
  start the host application, a repo, a pipeline, or a service.

  Machine (`--format json`) and operator output are both total functions of one
  canonical `AshReplicant.Doctor.Report`, so they cannot disagree. Missing
  privileges, unknown checkpoint state, replica identity, the retention horizon
  (`retention_extended` → `retention_at_risk` → `retention_lost`), contract
  drift, and the dependency/source version axes each carry their own reason
  atom. Reasons are a closed vocabulary and `detail` is a fail-closed allowlist
  of catalog identifiers, so no connection option, publication name, source
  identity, slot name, watermark, or row value reaches either format. A leg
  that could not be judged is reported `skipped` with the reason, never passed.
  Exit codes are `0` clean, `1` a failed check, `2` warnings only, and `3` an
  invocation that could not be diagnosed at all — distinct from `1` so a
  monitoring caller can tell an unhealthy deployment from a bad invocation.
  A never-matching `ignored_sources` entry now warns (`ignore_never_matches`).
  A permission or catalog-statement fault after connection is now reported as
  `privilege_probe_missing` / `source_probe_failed` while reachability remains
  passed, rather than misclassifying a responding server as unreachable.

  Coverage rules are reused, never re-implemented: `Coverage.evaluate/3`,
  the new `Coverage.replica_identity_check/2` and
  `Coverage.probe_identity_check/2` delegates to the existing private rules
  (so replica identity is reported even when an earlier rule short-circuits),
  and `Identity.classify_stored_contract/3` for drift.
  Missing declared tables remain a concrete `source_table_missing` coverage
  failure instead of being masked as an unjudgeable census, and replica
  identity is skipped independently when its relation does not exist. The
  identity probe now reads `pg_control_system().system_identifier` on every
  supported PostgreSQL 15 through 18 release rather than weakening PG15–16 to
  a database-name-only comparison.

- **Guarded 0.4.0 to 1.0.0 package upgrade and rollback.**
  `mix ash_replicant.upgrade 0.4.0 1.0.0` requires explicit per-sink source
  identity bindings, classifies the selected destination without printing
  identity-bearing source diffs, converts static 0.4 supervision to the
  generated `AshReplicant.Pipeline`, removes only the compile-time
  `apply_ledger` marker, and writes the guarded host migration plus the exact
  current AshPostgres resource snapshot (including a Repo-configured custom
  snapshot path). The migration upgrades populated or empty legacy tables in
  one locked transaction, refuses shared/ambiguous/foreign/interrupted state,
  and retains a checksummed rollback ledger. Down refuses after any durable
  1.0-only state or watermark change; the published procedure requires database
  rollback before package downgrade and otherwise says to restore from backup
  or remain on 1.0. A real consumer-process fixture proves redacted dry-run,
  apply, migration up/down, and no host application or pipeline start.

- **Data-boundary guard-mutation gates** (roadmap D7 / SEC01, ADR-0003).
  `scripts/run-mutation-gates.py` proves the fail-closed data-boundary guards
  are OBSERVED by the no-database focused tests: each of its 53 matrix cells
  removes exactly one production guard, removes one sibling call site of a
  shared guard, or moves one notifier guard after its first effect — across
  tenant absence, tenant reassignment, replica identity,
  sensitive type shape, sink-action multitenancy bypass, dynamic destination
  participants, notifier load drift, snapshot fingerprint collisions, and
  append identity, and requires the named focused selector to go red with a
  property-specific fingerprint. Mutants run serially in an isolated
  temporary project copy (dependencies copied and made read-only, mutant and
  restored BEAM digests proving build identity, `ASH_REPLICANT_TEST_URL` and
  Mix path redirections deleted from every child, zero `TestRepo` starts
  asserted); runner output is structural and value-free, SIGINT/SIGTERM
  teardown kills and confirms the child process group before scratch cleanup,
  and a sentinel self-test drives every
  failure class — missing/duplicate anchors, stale builds, restoration
  drift, baseline failures, vacuous mutants, wrong reds, timeouts with live
  descendants, and internal errors — proving no child byte reaches the
  runner's own output. The matrix runs once in the no-database CI job and is
  pinned by the release contract.
  - The pure B4 tri-modal tenant-transition tests moved from the
    `:integration`-tagged apply suite into `resolver_test.exs` so the
    reassignment guards have a no-database observation channel, gaining a
    tripwire for an update with NO old tuple on a tenant-scoped resource;
    live source pins now hold the `Apply`/`Apply.Scd2` tenant-pair preludes
    and extend the notifier-load guard count to the snapshot mark and retire
    call sites.

- **Fresh-install Igniter path with a tied-out manual equivalent** (roadmap
  D1/I01). `mix ash_replicant.install` — reachable as
  `mix igniter.install ash_replicant` — generates the Ash domain, the checkpoint
  resource, the sink, and the pipeline supervisor; registers the domain in
  `:ash_domains`; supervises the pipeline; imports AshReplicant's public DSL
  formatter metadata; and queues
  `mix ash.codegen install_ash_replicant`, so the checkpoint migration comes
  from the host's own resource snapshots rather than a shipped template that
  could drift. `--repo`, `--slot`, `--domain`, `--checkpoint`, `--sink`, and
  `--pipeline` override discovery and naming. Igniter is an **optional**
  dependency: without it the task prints the instruction to add it, and no
  shipped library code depends on it.
  - **Nothing speculative is written.** The installer emits no connection,
    publication, source identity, or key material — a plausible-looking
    placeholder is worse than an absent one — so a fresh install compiles and
    boots as a no-op. Re-running it over an installed project changes nothing.
  - **`AshReplicant.Pipeline`** is the new generated operator wiring: a host
    supervisor that supervises no children until
    `config :otp_app, MyApp.Replicant.Pipeline` supplies `:connection`,
    `:publication`, and `:source_identity`, and that RAISES on a
    present-but-incomplete configuration rather than supervising nothing (a
    silent outage). Its owner child stays `:temporary`, so a halt remains
    permanent (ADR-0014). Its messages name missing KEYS, never their values.
  - **A closed structural refusal set, each writing nothing:** malformed module
    names; an illegal PostgreSQL slot; no, ambiguous, unknown, or non-AshPostgres
    repo; incomplete project facts; a foreign target module; an unreadable
    existing binding; and checkpoint, sink, or pipeline identity drift.
    Re-keying a live sink would abandon its durable checkpoint row and
    re-deliver from the new slot's position, so the installer stops and names
    the resolving flag or structural fact.
  - The README's "Manual installation" block is tied to the installer's actual
    output by a test comparing parsed module/`use` contracts, so the documented
    hand path cannot drift from the generated one. Red-capable tripwires cover
    every refusal, the fail-closed pipeline admission, exact AST ownership,
    formatter import/export, the idempotency short-circuits, and the doc tie-out.
- **Continuous invariant census** (ADR-0019, roadmap C5/C01). The existing
  temporary `PipelineOwner` now schedules one jittered, bounded worker that
  enters through the same owner-liveness, destination-generation, and pinned
  dynamic-Repo guard as delivery callbacks. It rechecks the live destination
  and source contract, the durable source-bound checkpoint plus authenticated
  contract, and the full publication/column/type/RIF coverage even on a quiet
  stream. Drift halts immediately; timeout/unreachable/checker faults are typed
  non-pass states and the exact consecutive-fault budget halts
  `:census_unverifiable`. Schedule-after-settle timing, worker teardown, and
  mutation gates prevent overlap, orphan work, and vacuous green checks. A
  drift result that races its timeout still halts immediately, and stored
  contract terms decode in safe mode so checkpoint bytes cannot intern atoms.
- **Immutable append-log delivery** (ADR-0018, roadmap C4). A generated sink is
  now exclusively `sink_kind: :state_mirror` (the default — every existing host
  is unchanged) or `:append_log`, and an append sink records inserts, updates,
  deletes, truncates, logical messages, snapshot rows and batches as immutable
  events through a host-owned Ash create action.
  - `use AshReplicant.Sink` accepts `sink_kind:` and, for an append sink, the
    required `initial_state: :snapshot | :go_forward` — its ONE declared
    initial-state intent. Activation rejects a sink whose mapped resources
    disagree with its kind (`:sink_kind_mixed`) and an intent that contradicts
    the `snapshot:` start option (`:initial_state_mismatch`).
  - `replicant do append_log true end` marks a host AshPostgres resource an
    append target. It declares its own structural attributes (source system,
    source database, slot, commit LSN, ordinal, operation, origin, snapshot
    attempt), optional message prefix/content attributes, the immutable create
    action (`append_action`, default `:append`),
    and the append identity (`append_identity`) — verified at compile time by
    `ValidateAppendLog`, which also refuses SCD2 history, snapshot provenance,
    and the state-mirror truncate policies on an append target. `on_truncate`
    gains `:append` (record the structural truncate event), admitted only on an
    append target and only when no tenant source is declared.
  - The append identity is exactly `(source system, database, slot, commit LSN,
    ordinal)`. Delivery upserts against it with an EMPTY `upsert_fields`, which
    renders as a no-op conflict clause: a re-delivered WAL position appends ONCE
    and never overwrites the stored payload. Effect-once still rests on the
    append and the checkpoint committing in one locked destination transaction.
    Every non-attempt structural attribute is non-null, and the verifier rejects
    manual append actions or arbitrary action/global create changes that could
    rewrite the admitted identity after input validation.
  - Operation shapes are explicit and value-safe. A delete appends the admitted
    old record; a truncate is a structural event with no payload; a backfill row
    carries origin `"snapshot"` plus the checkpoint-owned attempt id, reusing
    none of the state-mirror row-provenance attributes. A routed message appends
    through the same action with operation `"message"`: transactional messages
    use the commit LSN/shared ordinal and standalone messages use their WAL LSN
    with ordinal zero. Payload mapping, tenancy and sensitive-type classification
    are the state-mirror rules unchanged. Every append source is activation-gated
    on `REPLICA IDENTITY FULL`, so a delete can never silently degrade to a
    primary-key-only event.
  - A go-forward append sink implements `handle_slot_origin/2` and persists the
    log's IMMUTABLE origin floor on its first admitted activation (new checkpoint
    attribute `origin_floor`; nullable, always NULL for a state mirror, so the
    regenerated migration is additive and needs no data capture). Later reconnect
    origins are resume facts: a slot CREATED this session arriving at a log that
    already claims a floor halts `:append_origin_gap`, and an appended event
    above the durable checkpoint halts `:append_frontier_divergent`.
    Replicant append sinks do not idle-advance over filtered WAL; a reused origin
    above the durable checkpoint therefore halts as an out-of-band gap. Quiet
    append publications use a normal published heartbeat to release retained WAL.
  - New closed error reasons: `:append_origin_gap`, `:append_origin_invalid`,
    `:append_frontier_divergent`. New AshOnetime invocation label `:append`.
    The public Replicant floor is now 1.2.3, whose append callback lifecycle
    retains filtered WAL until an actual append delivery or heartbeat advances
    the durable checkpoint.
- **Sink-owned incremental snapshots are restartable and physically
  effect-once** (ADR-0017, roadmap S03). Generated sinks now expose
  `snapshot_progress/0`; activation accepts Replicant 1.2.2 incremental mode
  only when every mapped resource declares `snapshot_provenance true`.
  - `snapshot_progress/0` locks the source-bound checkpoint and durably arms a
    random attempt before Replicant can start its reader and stream. Before the
    first chunk it returns `:backfill_pending`, so a crash after slot creation
    resumes the reader instead of abandoning the backfill. Owner or transport
    restart returns the exact previously committed opaque token and reuses the
    attempt.
  - Each bounded chunk commits its host effects, row fingerprint/membership,
    exact progress token, and durable operation-key ordinal cursor in one
    destination transaction. A failed chunk advances none of them.
  - Streamed inserts and updates during an armed/active backfill run the normal
    host action and stamp the active marker before advancing the stream
    watermark; deletes remove/close normally. Sink-owned transaction batches
    apply the same rule under their one trailing watermark write.
  - An SCD2 stream version committed before its table's snapshot window remains
    the current comparison target even when it opened above the snapshot floor.
    A matching current-read snapshot row coalesces through provenance instead
    of attempting a second open version.
  - Incremental completion is Replicant's empty at-least-once
    `handle_snapshot/2` call. It retires unseen rows per destination tenant
    scope, stores the exact token plus its SHA-256 replay fence, and never
    regresses the stream watermark. Matching redelivery no-ops before any scan.
  - In-flight progress is hash-bound inside the authenticated state envelope,
    so a valid replacement token cannot skip work. State/progress tamper,
    impossible pairing, incomplete-attempt contract drift, and missing key
    versions fail closed. A completed fence survives later admitted contract
    drift so deployment cannot brick streaming. A durable rewrite rotates the
    envelope to the active retained key; after completion the old key can be
    removed.
  - Black-box gates over the fetched Replicant artifact pin current-read
    collision filtering (insert/update/delete/key change), keyed three-attempt
    contention exhaustion, keyless redo signaling, reconnect accounting, and
    pending-chunk backpressure.

- **Whole-table (V1) snapshot retry is now physically effect-once** (ADR-0017,
  roadmap S02). A retry no longer repeats a committed host business effect for
  a row that did not change. Converging to the same final state was never proof
  of this: a create, destroy, or SCD2 close can carry an append-only local
  effect even when a later upsert converges to identical bytes.
  - **One checkpoint-owned attempt.** The checkpoint row carries a versioned,
    HMAC-authenticated, strictly decoded `AshReplicant.Snapshot.State` envelope:
    mode, status (armed/active/complete), a cryptographically random 256-bit
    attempt id, the V1 delivery-run id, the bound contract digest, the
    provenance key version, and the completion replay fence. It is read and
    written under the checkpoint row lock, which serializes chunks, completion
    and retirement against each other across nodes. Undecodable, tampered,
    impossible, or contract-drifted state fails CLOSED
    (`:snapshot_state_invalid`) — never a silently fresh attempt.
  - **One delivery run per activation.** `AshReplicant.PipelineOwner` activation
    mints a 256-bit `delivery_run`. The first actual `handle_snapshot/2`
    callback of a run binds it to a fresh attempt; later callbacks in that run
    reuse it; an operator-authorized re-export under a LATER owner rotates the
    attempt even when PostgreSQL returns the same consistent point.
    `first_for_table?` carries no attempt identity.
  - **Fingerprint-gated row effects.** For a `snapshot_provenance true`
    resource, each row resolves its tenant and current open target, recomputes
    the canonical fingerprint, and — on a match — invokes ONLY the private mark
    action. A changed or absent row goes through the normal host business action
    and is then stamped. An UNKNOWN comparison answer (dropped key, unknown
    encoding version, non-deterministic value) halts
    (`:snapshot_provenance_unavailable`) rather than degrading to "changed".
    Key rotation re-stamps unchanged rows under the active version.
  - **Fenced completion and tenant-scoped retirement.** Completion locks the
    checkpoint, checks the permanent V1 replay fence BEFORE any row scan (same
    delivery run and LSN → no-op, so a redelivered completion cannot retire a
    later stream write), then enumerates every destination tenant scope and
    retires only managed open rows whose marker differs, through the host's own
    retire action with `tenant:` set. Attribute multitenancy enumerates the
    verifier-approved discriminator with `SELECT DISTINCT` through the admitted
    Repo; global and non-multitenant resources take one scoped pass. SCD2
    retirement closes the open version and never touches closed history.
  - **`snapshot_tenant_scope_action`** (new DSL option) is REQUIRED for a
    non-global `strategy :context` multitenant resource with
    `snapshot_provenance true`: a private generic action returning the array of
    retained tenant contexts. Context multitenancy has no discriminator column,
    so the host is the only authority on which scopes exist — including one
    wholly absent from the source attempt. A missing, raising, or malformed
    enumeration fails CLOSED (`:snapshot_scope_incomplete`).
  - The snapshot mark, retire, and tenant-scope actions are now admitted
    manifest roots, walked for participants and tied out like every other mapped
    action. Two new invocation labels (`:mark_seen`, `:retire_unseen`) give them
    their own operation identity.
  - Three new reasons join the frozen taxonomy (additive per ADR-0011):
    `:snapshot_state_invalid`, `:snapshot_provenance_unavailable`,
    `:snapshot_scope_incomplete`.
  - Incremental mode reuses this envelope and row contract; its progress,
    stream-membership, ordinal cursor, and token-hash fence are now live.

### Changed

- **No snapshot callback clears a resource any more** (ADR-0017). Pre-S02,
  `handle_snapshot/2` issued a whole-resource `DELETE` on `first_for_table?` for
  redo-safety. That repeated every committed host business effect on a retry and
  could erase a stream-applied row, so it is gone — `first_for_table?`
  authorizes no deletion.
  - For a resource with `snapshot_provenance true`, stale rows are retired at
    fenced completion instead, per tenant scope, through the host retire action.
  - **A snapshot-backed resource that does NOT opt into `snapshot_provenance`
    now keeps rows the source has dropped.** There is no membership marker to
    retire them by. Nothing is deleted that was not deleted before — the change
    is strictly less destructive — but a host relying on the old wipe for
    redo-safety must declare `snapshot_provenance true` (plus the two protected
    attributes and the private mark/retire actions) to get retirement back. See
    `usage-rules.md`.
- **Checkpoint schema: `snapshot_generation` is replaced by `snapshot_state`.**
  Nothing ever wrote `snapshot_generation` (it was reserved and inert), so the
  regenerated migration drops an always-NULL column and adds an always-NULL one.
  Hosts run `mix ash.codegen` and migrate; no data capture is required.
  `snapshot_progress` is now written atomically by incremental chunks and
  completion.

- **Snapshot provenance and retirement contract** (ADR-0017, roadmap S01). A
  mirror resource can opt in with `snapshot_provenance true`, declaring two
  protected internal attributes — `replica_fingerprint` and
  `replica_seen_attempt` — plus a private mark action and a private retirement
  action. A snapshot retry can then tell an unchanged row from a changed one
  and skip repeating the host's append-only business effects.
  - `AshReplicant.Snapshot.Provenance` computes the fingerprint: an
    HMAC-SHA-256 over a canonical, type-tagged, length-prefixed encoding of the
    mapped action inputs plus the resolved tenant and resource identity, tagged
    with both the encoding version and the key version. Keys come from
    `:ash_replicant, :snapshot_provenance_keys` (same validated shape as
    `:message_digest_keys`). Rotation retains old versions; a missing key,
    unknown encoding version, or non-deterministic value fails CLOSED rather
    than reporting the row as changed.
  - `AshReplicant.Snapshot.MarkSeen` is the only write path to the two
    attributes, stamping them from the sink-supplied changeset context via
    `Ash.Changeset.force_change_attribute/3`. A missing or malformed context
    fails the changeset closed.
  - `AshReplicant.Resource.Verifiers.ValidateSnapshotProvenance` moves the whole
    contract to build time: attribute shape, and the guarantee that NO action
    accepts either attribute or declares an argument named for one. It also
    rejects `MarkSeen` in the global `changes` block or on any action other than
    the configured private mark action, leaving one provenance-write owner.
    `ValidateActionMultitenancy` now also rejects `multitenancy :bypass` /
    `:bypass_all` on the two provenance actions.
  - Activation preflights the key configuration whenever a mapped resource opts
    in, and refuses to start without it.
  - `snapshot_provenance` defaults to `false`: an existing resource compiles and
    behaves exactly as before. V1 uses the contract for effect-once retry and
    incremental mode requires it for activation.

### Documented

- The guided tour notebook gains sections for the 1.0 operations surface:
  the continuous census (§12), runtime status & tombstones with a runnable
  `AshReplicant.Status.classify/1` demo (§13), typed telemetry & recovery
  horizons with the complete `emitted_event_names/0` inventory (§14), and
  the fault → state → operator matrix with the `docs/RECOVERY.md` link
  (§15). Version references (README banner, install snippet, notebook)
  move to 1.0.0.
- Record the approved 1.0 release design as ADRs 0017-0021 and pending hardening
  amendments to ADR-0010/0015. ADR-0017's snapshot restart protocol is now live;
  the later append-log, continuous assurance, install/doctor, expanded support,
  and publication records remain proposed release gates.

### Breaking

- A notifier attached to a mirrored resource whose load statement is
  non-empty must now route it through the new `AshReplicant.Notifier`
  wrapper in addition to declaring `AshReplicant.DestinationParticipant`.
  Replace `load/2` with `preload/2` and add `use AshReplicant.Notifier`
  after `use Ash.Notifier`; the wrapper defines `load/2`. Admission proves the
  live callback actually enters that wrapper on both stability probes — a
  retained behaviour marker cannot hide an overridden `load/2`. It rejects
  an unwrapped one with
  `{:destination_notifier_unwrapped, resource, action, notifier}`, and a
  statement or declaration that will not reproduce itself between two
  consecutive calls with
  `{:destination_notifier_unstable, resource, action, notifier}`. Notifiers
  with no load statement are unchanged and need nothing. Ash re-derives the
  statement at delivery, so the declaration alone bound nothing: only the
  wrapper sits in that call path (ADR-0010's 1.0 amendment, now landed).
- The generated checkpoint resource is now **default-deny** (roadmap B7 /
  ADR-0014): `use AshReplicant.Checkpoint` generates `Ash.Policy.Authorizer`
  with an empty policy set, forbidding every external actor on every action.
  The sink and operator paths run `authorize?: false` (unchanged,
  effect-once is unaffected). Hosts that read or write the checkpoint from
  their own code without an authorize bypass must now declare a `policies
  do` block granting that access, or pass `authorizers: []` to reproduce
  the earlier unguarded shape.
- `AshReplicant.start_link/1` now returns the `AshReplicant.PipelineOwner`
  pid (previously the Replicant pipeline pid); both are opaque handles and
  `stop_supervised/1` is unchanged. The owner is not linked to the caller
  (a caller finishing never takes a live pipeline down), but a
  host-supervision-tree shutdown now also stops the pipelines owned by
  that tree.

### Added

- **Bound notifier load statements (ADR-0010 1.0 amendment).** The
  destination manifest now carries, for every admitted action, each
  notifier's load-statement digest and declared action-closure digest
  (`Manifest.notifier_loads`, inside `Manifest.digest`). `AshReplicant.Notifier`
  compares both before handing Ash the statement; admission and delivery also
  verify the live `load/2` still routes through that comparison, and
  `AshReplicant.Apply.Context.verify_notifier_loads!/4` re-checks immediately
  before every sink-driven host action — mirror upsert and destroy, SCD2
  close and open, snapshot `bulk_create`, and message routes — for what the
  wrapper cannot see. Three additive reasons join the frozen taxonomy
  (ADR-0011) under the existing destination tuple:
  `{:invalid_destination_config, :notifier_load_drift}`,
  `{:invalid_destination_config, :notifier_load_unadmitted}`, and
  `{:invalid_destination_config, :notifier_load_probe_failed}`. All are
  value-free and survive the sink's scrub, so operators can branch on them.

- Require fetched Replicant `>= 1.2.3 and < 2.0.0-0` and pin the release lock to
  public Hex 1.2.3. The dependency contract now proves slot-origin rejection,
  typed telemetry value-shape enforcement without value leakage, and bounded
  keyed-snapshot contention plus pre-first-chunk pending recovery; CI's exact
  floor and rollback guidance use 1.2.3.

- **Atomic sink-owned batch delivery (roadmap C2 / ADR-0016).** The generated
  sink now implements `handle_batch/1` unconditionally, and
  `AshReplicant.start_link/1` accepts and forwards `:batch_delivery`
  (`[max_transactions: n, max_delay_ms: ms]`; a malformed value fails closed
  `{:error, :config_invalid}` at start — previously the option was silently
  withheld and batching was unreachable). With `batch_delivery` set, delivery
  routes through one `handle_batch/1` call per flushed batch: the ascending
  transactions and their transactional messages apply through the same
  single-pass core as `handle_transaction/1` (lazy spilled streams are never
  materialized), the checkpoint advances to the batch's highest LSN in the
  SAME destination transaction after all effects, and any frontier at/below
  the watermark skips — effect-once (dup = 0) holds across a mid-batch
  teardown. New telemetry: `[:ash_replicant, :sink, :batch_applied]` (one
  event per flush) and the typed `txn_count` metadata key; the per-transaction
  `:applied` event does not fire in batch mode.
- **Logical-message actions (roadmap C1 / ADR-0015).** `use AshReplicant.Sink`
  accepts `message_routes` (`{"prefix", Resource, :action}` triples routing
  `pg_logical_emit_message` output to host create actions) and
  `ignored_message_prefixes`. A sink declaring either exposes
  `handle_message/2` and the pipeline starts with `messages: true`
  automatically. Every routed action must carry the closed AshOnetime message
  profile (idempotency claim keyed on source+slot+LSN with a versioned
  host-keyed content digest as the fingerprint — configure
  `:ash_replicant, :message_digest_keys`; an optional `external_effect` module
  rides AshOnetime's three-state recovery). Transactional messages ride their
  transaction interleaved with the row changes by ordinal; standalone messages
  apply effect+claim+watermark atomically (local) or finalize-then-watermark
  (external). An unknown prefix halts fail-closed
  (`:message_prefix_unmapped`, a new closed reason); `byte_size` joins the
  typed telemetry measurement set for `[:ash_replicant, :message, :applied]`
  and `transactional` joins the typed metadata keys.
- `AshReplicant.PipelineOwner` (roadmap B7 / ADR-0014): one owner per live
  resolver generation. It runs the full activation chain (same validation,
  preflights, lock, and synchronous error shapes), records itself as the
  generation's owner, and monitors the Replicant pipeline — when the
  pipeline exits (fail-closed halt, crash, external stop, host-tree
  shutdown) it erases only its own generation and clears the snapshot
  ordinals, so a halted slot is immediately re-activatable instead of
  wedged on `:slot_already_active`. `child_spec/1` starts it as a
  `:temporary` child (id `{AshReplicant.PipelineOwner, slot_name}`, so a
  duplicate slot in one tree fails at supervisor start). A generation
  whose owner has died fails closed at callback entry (the pipeline halts
  itself) and is replaced — reaping any orphan pipeline — by the next
  activation or offline operator function; offline adopt/reset/acknowledge
  no longer wedge on a stale entry. Replicant retains transport ownership
  throughout.
- ADR-0014 (`docs/adr/0014-internal-trust-and-lifecycle-ownership.md`)
  governs the internal-trust and lifecycle-ownership frame (and retires
  the gap-list row "Tenant-blind layering and pipeline ownership").
- `AshReplicant.DestinationParticipant.operation_key/2` now requires an
  `:invocation` label in the operation context (the sink mints it; manual
  minters — tests, replay probes — must carry the mint-site label). Closes the
  intra-change AshOnetime key collision where one change's two SCD2 closes
  shared a key and the second close replayed the first's stored response
  (ADR-0010). Upgrade note: sink-side claims live and die in the SAME
  transaction as their effects and the checkpoint (atomic), so no sink-side
  durable claim can survive across the upgrade — but any HOST-side store
  holding manually-minted keys under the old 6-component encoding must be
  drained before upgrading; admission already rejects independent-commit
  claims, so this only affects out-of-band host tooling.
- A notifier whose `load/2` returns a non-empty statement must implement
  `AshReplicant.DestinationParticipant` (`:notifier` kind): its dependency
  pre-load read executes inside the admitted transaction regardless of notify
  gates (ADR-0010).
### Added

- Completed value-free boundary: `catch :throw`/`:exit` at all six sink bodies;
  the schema-change fault path fires the sink's own `:halted` with the
  structural reason (previously mislabeled `:decode_failure` by the framework
  wrapper) (ADR-0009).
- Typed telemetry: per-key metadata types, a closed measurement-key set
  (`byte_size` reserved for C1), count-only off-allowlist raises, and a
  conformance integration gate over every emitted event name.
- `AshReplicant.Sql`: the one identifier quoting home (PG-canonical doubling,
  control-character rejection) — admission-time identifier validation in the
  manifest walk; all raw-SQL sites routed through it (ADR-0009).
- The action-contract freeze table (live-reflection source-pin test), the
  reason-space enumeration, and the Ash-bump grep procedure (CONTRIBUTING).
- Release-contract absence gates: `apply_ledger` (exactly the two allowlisted
  fail-closed lines) and a secret-literal scan over `lib/`.
- `AshReplicant.Apply.Context.invocation_labels/0` and
  `AshReplicant.DestinationParticipant.operation_components/0` (the single
  component-list home).
- Activation source-catalog preflight (roadmap B3): missing expected tables,
  unignored publication tables, unmapped columns, missing declared columns,
  stale skips, invalid source types, and wrong replica identity halt before
  any checkpoint advance; the check re-runs at every reconnect; an
  unreachable source defers the verdict. `ignored_sources` declares
  intentional partial publications. ADR-0008.
- Tenant reassignment is fail-closed (roadmap B4): both tenants resolve
  before any write; an absent/blank/false/raising old side — or a missing
  `old_record` — halts value-free; SCD1 relocates, SCD2 terminally closes
  under the old tenant. ADR-0001 amended.
- `AshReplicant.adopt_checkpoint/3`, `AshReplicant.reset_checkpoint/2`, and
  `AshReplicant.acknowledge_checkpoint_timeline/3` operator recovery surfaces,
  plus `AshReplicant.Checkpoint.Identity.refuse_ambiguous_legacy_rows!/1` /
  `legacy_checkpoint_row_count/1` for the slot-only upgrade path.
- ADR-0007 records the source-bound, serialized checkpoint decision.
- Adopt Replicant `>= 1.0.0 and < 2.0.0-0` from Hex, with current 1.1.0 and
  exact-floor 1.0.0 compatibility gates. Generated sinks now require and compare
  the actual replication-session system/database identity before checkpoint lookup.
- ADR-0011 pins the closed error-reason set and the telemetry event-name
  inventory as public contract (additive growth only; removal/rename is
  breaking with migration notes), and ADR-0012 governs the snapshot
  run-scoped ordinal space — the axis the per-invocation operation keys
  depend on. Both record shipped, freeze-tested decisions and assign the
  roadmap ownership the gap list was missing.
- Add live Replicant 1.1.0 proofs for actual-session ordering, v1 snapshot-to-stream
  convergence, post-handoff restart, and operator-reset retry after an incomplete snapshot.
- Add AshOnetime 0.6.0 as the governed idempotency dependency for the logical-message
  actions planned for 1.0.0 and for admitted local auxiliary actions that need a
  WAL replay guard. The permanent commit-LSN checkpoint remains the transaction
  replay and resume authority.
- Add a deterministic recursive destination manifest covering checkpoint, mapped,
  framework-reached, SCD2, and declared auxiliary actions. It rejects foreign or
  dynamic Repos, non-Postgres resources, missing/opaque/cyclic participants, and
  `touches_resources` mismatches before delivery, then pins one effective Repo and
  generation through commit or rollback.
- Add `AshReplicant.DestinationParticipant` and a WAL-safe AshOnetime admission
  profile for local auxiliary actions: exact source/database/slot/LSN/ordinal/
  participant identity, private operation key, same-transaction fail-closed store,
  and explicit rejection of nonce, independent, external, and opaque profiles.
- Add independent CI paths for no-database tests, exact-floor/current-lock/latest-Ash
  live PostgreSQL integration, migration drift, Dialyzer, warnings-as-errors docs,
  and selector-free Hex package inspection. Checked-in assertions reject missing,
  skipped, invalid, excluded-without-authorization, or failing test evidence.
- Pin third-party CI actions to immutable commits, assert the executing
  Elixir/OTP identity, capture raw test failures without publishing values, and
  mutation-test the release-evidence, workflow, documentation, and migration
  checkers against masking and constant-accept regressions.
### Changed

- **Breaking:** an unmapped publication table now HALTS
  (`:source_table_unmapped`) instead of the silent partial-publication
  skip — declare `ignored_sources` for intentional partial coverage. An
  unaccounted delivered column halts (`:source_column_unmapped`).
  `:replica_identity_changed` and `:type_changed` schema changes always
  halt regardless of `on_schema_change :ignore`.
- **Removed:** `Resolver.writable_target/2` (dead code) and
  `Resolver.tenant_changed?/2` (its fail-open caveat is the class B4
  closed).
- **Breaking:** the generated checkpoint resource is source-bound — the
  composite primary key is `(source_system_id, source_database, slot_name)`
  from the actual replication session, with `source_timeline`,
  `publication_contract`/`publication_fingerprint`, nullable-until-first-commit
  `commit_lsn`, reserved snapshot-frontier columns, timestamps, the
  `:source_slot` identity, and a named `:operator_reset` destroy action. The
  slot-only `:unique_slot` identity is gone and the shape change requires a
  migration; use `mix ash_replicant.upgrade 0.4.0 1.0.0` and follow the
  rollback boundary in `usage-rules.md`.
- The sink binds the checkpoint row inside `handle_session_identity/2` (now a
  mutating, lease-held callback) on every connect: a foreign same-slot
  identity, a changed timeline, a watermark ahead of the session's WAL flush
  position, or an incompatible contract transition halts fail-closed with
  value-free reasons and a `[:ash_replicant, :checkpoint, :conflict]` event.
- Admission takes the checkpoint row `FOR UPDATE` inside the destination
  transaction; lower/equal LSNs never regress or reapply and concurrent
  callers produce one effect. An absent row at admission is a permanent
  `:checkpoint_unbound` halt (restart re-binds). The v1 snapshot handoff no
  longer regresses the watermark on a re-delivered consistent point.
- Serialize resolver activation per slot, generation-check rejected-start cleanup,
  and forward Replicant's safe `streaming`, `max_inflight_lag`,
  `max_command_retries`, and `failover` transport options. Incremental snapshots,
  batch delivery, and logical messages are now live under their owning contracts.
- Extend the physical effect-once guarantee from committed streaming transactions
  and atomic snapshot batches to V1 and incremental snapshot retry through the
  checkpoint-owned provenance protocol and permanent completion fences.
- Require Elixir 1.20.3/OTP 29 and the AshPostgres 2.11 dependency family for the
  1.0.0 release line.
### Security

- Raise the 1.0.0 dependency floor to audit-clean Ash 3.31.3 and exclude Ash 4
  prereleases; resolve Postgrex 0.22.4 and ymlr 5.1.6 so `mix hex.audit` and
  `mix deps.audit` report no known advisories.
- Make generated delivery callbacks invoke the admitted sink implementation
  directly; remove the overridable effect hook that could acknowledge WAL without
  applying rows/checkpointing. Reject data-layer `SetContext` redirection and
  behavior-conforming external AshOnetime caches at destination admission.
- Give v1 snapshots ONE continuing operation-ordinal space per run (keyed by the
  exported consistent point). A per-table space minted identical operation keys
  for table A row i and table B row i whenever two mapped resources shared one
  participant atom, and AshOnetime replayed A's stored response for B — silently
  suppressing B's declared auxiliary effect. Proven live by a two-table
  same-participant snapshot marquee.
- Reject unknown or removed `use AshReplicant.Sink` options at compile time
  (including the removed `apply_ledger`) instead of silently dropping them — a
  host upgrading across the removal now gets a compile failure, not a
  silently-gone ledger.
- Admit the dynamic (MFA) `set_context` form only when the module behind the MFA
  declares its effects through `AshReplicant.DestinationParticipant`; static-map
  contexts still may not replace `:data_layer`. The core-code fingerprint now
  covers every delivery-reachable module including the value-free telemetry
  allowlist enforcer.
- Close four cross-vendor-admission bypasses found by the peer review: a
  `set_context` may no longer touch `:shared` (Ash promotes it over the whole
  context, so a nested `shared.data_layer` redirected the destination) or the
  sink-owned `:ash_replicant_operation` identity (a forged operation context
  would mint one replay key for every row); `prepare build(context: ...)` is
  rejected (Ash.Query.build's context option redirects `data_layer`); and every
  admitted action — including declared auxiliary participants — must keep its
  tenant scoping (`multitenancy :bypass`/`:bypass_all` is rejected, closing
  cross-tenant auxiliary effects). Streaming transactions carry an explicit
  120s timeout (the per-change generation guards can exceed DBConnection's 15s
  default at scale, deterministically wedging replication), and a sink callback
  defined BEFORE `use AshReplicant.Sink` now also fails compilation (it would
  win dispatch and skip the generation guard, activation lock, and repo pin).
- Completed the cross-vendor value-free closure over every error-shaped input:
  `Error.scrub`/`Error.scrub_caught` trust no field of an incoming error
  struct — a forged `:reason` or `:shape`, via raise, throw, or the rollback
  verb, survives only as the closed typed reason — and the reason space is
  pinned to the library's finite set. The telemetry `span/3` is hand-rolled
  so an exception event carries the class only and no malformed-result path
  renders a value. `:bulk_create` joins the sink-owned context keys (a host
  `SetContext` over the framework's per-row snapshot index would alias a
  whole batch onto ONE operation key — the replay-suppression class), the
  generation code-fingerprint covers `AshReplicant.Sql`, and the legacy-row
  count probe routes through the quoting home. Gate-integrity pins: live
  mint-site label equality, a bidirectional mint-site ↔ frozen-label
  inventory, strict-walk cycle detection on the destination manifest, and a
  load-realistic await for the concurrent-start race.

### Added

- ADR-0013 governs the sensitive type-shape classification (AshCloak cloak
  attribute ∪ binary-storage attribute ∪ `skip`, verified by type shape at
  compile — never ciphertext; the tenant discriminator is never sensitive).
  The ADR gap list had retired this row by mis-attribution to ADR-0009
  (which governs the value-free boundary); the retirement paragraph now
  points at ADR-0013 and the corpus entry is registered.
- The public `@type reason` is pinned to `@closed_reasons` by a source-level
  test — the type had lagged ADR-0011's frozen set by 8 atoms
  (Dialyzer-silent) and narrowed the destination tuple variant to one atom;
  both fixed, and the next added reason must update type and set together
  or the pin goes red.
- Published-docs alignment sweep: the four doubled-path ADR links (README ×2,
  usage-rules ×2 — `docs/adr/docs/adr/…` → 404s) repaired; the checkpoint
  intro in `usage-rules.md` now states the source-bound triple (was the
  pre-0.4.0 slot-only shape); `docs/ROADMAP.md` is explicitly status-free
  (status of record = commit history + this changelog's `[Unreleased]`; the
  dead host-pinned derivation command removed); the frozen 2026-07-09
  closeout handoff carries a banner noting its commit IDs predate the
  history rewrite and do not resolve; `AGENTS.md`'s docs policy names the
  tracked notebook and all gitignored tool-state directories; `CLAUDE.md`
  names `../replicant` as the only sibling (ash_postgres is a Hex dep);
  the charter's Task-15 proof and ADR-0002's lock list are marked as
  point-in-time snapshots with derive-don't-state notes; the substrate
  version and battery URL in README/CONTRIBUTING are examples to derive
  from, not current-state claims; `AshReplicant.Sql`'s sanctioned-site
  enumeration includes the checkpoint legacy-probe count.

### Fixed

- The batteries' intermittent reds were fixed-budget flakes, closed by
  making the affected waits load-proportional (no product change — the
  pipeline behaved correctly in every observed red; only test budgets were
  miscalibrated to an idle host). Three instances: the v1-snapshot restart
  marquee's re-snapshot wait (a row-proportional phase: ~8-12s idle, 55s
  observed under concurrent host load against a ~24s poll budget — the
  postgres log's slot/stream timestamps pin the divergence; reproduced red
  under synthetic CPU load and green under the same load after the fix), the
  destination-lease test's 1s callback-entry assert (entry re-validates the
  admitted generation — a manifest walk plus a bytecode fingerprint whose
  file reads go through the serialized code server; ~4ms warm, observed >1s
  once under battery IO load coincident with a substrate checkpoint), and
  the concurrent-start race test's awaits (its own documented 5s flake of
  2026-08-15 re-appeared once at 15s in the no-DB battery; the ceiling now
  only bounds waiting — the start-gate asserts fire on the tasks' return
  values). The negative lease window (the 50ms `Task.yield`) is unchanged —
  load only makes a held lease more likely to hold.
- The value-free battery receipt now locates the failing ASSERTION: the
  structural formatter's `FAILED:` line appends the first stack frame from
  the repo's own code (`file:line`, identified by module namespace —
  dependency sources also live under `lib/`-shaped paths). Test name alone
  could not say which assert of a multi-assert marquee tripped; this
  investigation's third red stayed undiagnosable past the name exactly
  because of that gap. Structural only — authored names and file:line,
  never row values (ADR-0009).
- CI's from-clean `MIX_ENV=test` compile-WAE is green again (warm local
  builds had masked three fixture-warning classes shipped in the unpushed
  span): the marquee's auxiliary-carrying `close_version` declares
  `require_atomic? false` (its effect-recording change is non-atomic by
  design), the destination-walk loop fixtures are registered in their own
  domain, and `RaisingMfaOrder` moved to test support so a clean compile
  can verify the domain that references it.
- Admit the census preflight connection BEFORE starting a pool: a
  postgrex-UNRESOLVABLE `:connection` database (absent key with no
  `PGDATABASE`, or an explicit nil — postgrex discovers the missing
  `:database` key only inside the pool's async connect) now defers as the
  unreachable class immediately, instead of starting a pool that can never
  connect, logging `[error] missing the :database key` on every backoff
  retry while burning the checkout queue-timeout on every bind. The gate
  mirrors postgrex's own resolution (`Utils.default_opts/1` — the same
  resolution the replication stream applies), so a `PGDATABASE`-configured
  source is censused, never deferred, and the census and the stream cannot
  disagree. This is what made the live structural battery fail its own
  no-error gate with every test passing; a host misconfiguring the
  connection keyword hit the same doomed-pool burn at runtime. Sync-start
  failures return the structural `{:error, :unreachable}` (callers defer
  through their census-fault branch and never query or stop a placeholder
  connection), and the dead-for-pools `sync_connect: true` merge is dropped
  (only the replication connection reads that option).
- The forced-reconnect marquee captures the replication connection's
  expected `[error]` reconnect line (the `start_link_test` precedent), which
  otherwise order-dependently trips the same battery gate.
- Dialyzer green again: `legacy_checkpoint_row_count/2`'s spec now admits
  the `{:error, :checkpoint_probe_failed}` probe-failure leg its body
  already returns (the caller handled it), and the census preflight's
  catch-all scrub — unreachable once admission returns error-tagged
  connections — is removed (the closed-case shape `reconnect_check/5`
  already uses).
- The structural-test gate prints the offending lines on an
  uncontrolled-error trip (its raw capture is otherwise trap-deleted,
  leaving an intermittent trip undiagnosable when it does not
  re-reproduce).
- Reconcile public policy, snapshot, tenancy, notifier, and release-history
  documentation with live code. Host policies are not re-gated, the current
  adapter supports v1 snapshots only, and tenant reassignment requires the old
  tenant record shape.
- Split checkpoint policy introspection from its six live enforcement cases so
  `mix test --exclude integration` runs successfully without starting TestRepo.
- Cover SCD2 resources in migration drift and observe TestRepo start attempts in
  the same VM as the database-free suite.
- Decode release workflows as YAML, require independently executable gate steps,
  bind compatibility selection to its exact unlock/assert block, and validate
  visible non-contradictory runtime documentation. Independent mutations now
  cover every protected release-evidence decision.
- Reconciled the published docs with shipped code: the tenant-reassignment
  old-side fail-closed guard is SHIPPED (`:tenant_required` `side=old` /
  `:tenant_resolution_failed`, fail-closed before any write), not open
  roadmap work (README, usage-rules, CHARTER now say so); the live
  integration gate's PostgreSQL statement records the actual split (CI pins
  16, the local substrate is 18, the support matrix is PG15–18); relative
  ADR links normalize to the canonical GitHub form; and the cloak-upsert
  spike's PG16 note reads as the historical proof it is.
  `AshReplicant.Sql`, `AshReplicant.Apply.Context`, and
  `AshReplicant.Checkpoint.Identity` carry real moduledocs (their
  comment-docs, promoted) so the reference-checked docs gate is green over
  the surfaces the docs already advertised.

## [0.4.0] - 2026-08-03

### Added

- **`use AshReplicant.Checkpoint` accepts an `authorizers:` option**, so the generated
  checkpoint resource can carry `Ash.Policy.Authorizer` and enforce host-declared
  `policies do` blocks. The checkpoint is an internal watermark; a host that exposes its
  domain on a wire surface (JSON:API, MCP) previously had no way to lock the checkpoint
  down, because the macro emitted a resource with no authorizer and `policies` is not a
  declarable section without one. The sink still reads/upserts with `authorize?: false`
  on both paths (`Sink.Impl.read_checkpoint/1`, `upsert_checkpoint/2`), so effect-once is
  unaffected by whatever policies the host declares — including none, which fail-closes
  the resource to every actor except the sink. `authorizers:` defaults to `[]`, identical
  to the option Ash already defaults to, so existing hosts get the byte-for-byte prior
  resource (no behaviour change). Verified against live logical-replication Postgres:
  `checkpoint_policy_test.exs` proves the authorizer + policies are present, a non-system
  actor is denied (hard `Forbidden`), a system actor is allowed, and the sink's
  `authorize?: false` path bypasses both.

## [0.3.3] - 2026-08-02

> **Release provenance:** 0.3.3 was published to
> [Hex](https://hex.pm/packages/ash_replicant/0.3.3). Every packaged
> source/document byte matches commit
> [`3b61d3a`](https://github.com/baselabs/ash_replicant/commit/3b61d3a9ae553fb96ff26e9fcf581416af723843).
> The publishing checkout itself is not independently recorded. No `v0.3.3` Git
> tag or GitHub Release was created; current documentation does not invent one.

### Fixed

- **Tenant reassignment on the SCD2 path no longer leaves a double-current version.** The
  0.3.2 relocate fix covered only the SCD1 (upsert) path. On the SCD2 (validity-windowed)
  path a tenant reassignment (same business key, new tenant) left the OLD-tenant version
  OPEN forever while opening a fresh current version under the NEW tenant — the entity read
  as "current" under BOTH tenants (a silent double-current split; a per-tenant open-uniq
  index permits it, so no error surfaced). `Apply.Scd2` now terminally closes the old-tenant
  version on a resolved-tenant change (in addition to a business-key change), relocating the
  row. Regression test: `scd2_apply_test.exs` "tenant-reassigning update terminally closes
  the OLD-tenant version and opens under the NEW tenant".
- **Value-free preserved on the tenant-change check.** The reassignment predicate was
  promoted to `Resolver.tenant_changed?/2` and made scrub-safe: a raising `tenant_mfa`
  resolver is caught inside the check and reported as "not changed" (never propagating an
  unscrubbed row value out of the pre-apply tenant comparison, which sits outside the
  per-op scrub boundary). Both apply paths share the one helper.

### Notes

- Tenant-scoped mirrors REQUIRE `REPLICA IDENTITY FULL` on the source for reassignment
  detection: the check needs the old row's tenant, which is key-only under the default
  replica identity. Without RIF a genuine reassignment falls through to the pre-0.3.2
  behavior (SCD1: the colliding upsert; SCD2: the double-current) — the same `old_record`
  dependency already documented for tenant-scoped deletes/PK-changes.
- Reassignment detection also depends on a NON-RAISING tenant resolver. `Resolver.tenant_changed?/2`
  treats a raising `tenant_mfa` as "not changed" (value-free), so an MFA that raises on
  `old_record` makes a reassignment invisible and the caller keeps its non-relocating path.
  `tenant_attribute` resolvers never raise; this affects only `tenant_mfa` and is not a
  regression (no path handled reassignment before 0.3.2/0.3.3).

## [0.3.2] - 2026-08-02

### Fixed

- **Tenant reassignment no longer halts the mirror stream.** When a source row's tenant
  attribute changed (same PK, new `tenant_attribute` value), a resource declaring a
  tenant-scoped upsert identity (`identity :source_pk, [pk]` under attribute multitenancy →
  a `(tenant, pk)` unique index) would fall through to an INSERT under the new tenant that
  collided with the row's GLOBAL primary key (the still-present old-tenant row). The upsert
  raised, the sink transaction rolled back, and the checkpoint froze — a fail-closed poison
  pill that stalled delivery for ALL tenants and retained source WAL indefinitely. `Apply`
  now treats a resolved-tenant change like a PK change: destroy the old-tenant row (resolved
  from `old_record`) then upsert under the new tenant, relocating the mirror row. Triggers
  only when both tenants resolve and differ, so non-multitenant resources and key-only
  `old_record` updates (no REPLICA IDENTITY FULL) are unchanged. Regression test:
  `apply_test.exs` "tenant-reassigning UPDATE … MOVES the row to the new tenant".

## [0.3.1] - 2026-08-02

### Changed

- Widen the `replicant` requirement from `~> 0.1.0` to `~> 0.3` so consumers can adopt the
  current replicant line (0.3.x) without a resolver conflict. ash_replicant calls only
  replicant's stable core (`Replicant.{Change, SchemaChange, Sink, Transaction, lsn}`,
  `Replicant.start_link/1`, `Replicant.stop/1`); verified compatible against replicant 0.3.1:
  `mix compile --warnings-as-errors` clean and `mix test` 90 passed / 0 failed (unit suite;
  the `:integration` gate — 52 tests needing a live `wal_level=logical` DB via
  `ASH_REPLICANT_TEST_URL` — is owed in CI before publish). No API or behavior change.

## [0.3.0] - 2026-07-14

### Added

- **SCD2 history mirroring** — a per-resource opt-in (`history_strategy :scd2`) that
  mirrors a source table into a host-defined validity-windowed version table
  (close-current + insert-version) instead of overwriting current state. Effect-once,
  fail-closed multitenancy, value-free boundaries, and Critical Rule 1 preserved; new
  `ValidateHistory` compile verifier; `on_truncate :close`. Audit-log needs remain
  served by AshPaperTrail on an SCD1 mirror.

### Security

- **Multitenancy fail-closed at compile time — both tenant sources.**
  `ValidateMultitenancy` now requires an Ash `multitenancy` block whenever a
  `tenant_attribute` **or** a `tenant_mfa` is declared. Without a block Ash silently
  ignores the `tenant:` option the sink passes, so every tenant's rows mirror **unscoped**
  into one table — a proven fail-open with no runtime error. The `tenant_attribute` arm
  shipped 2026-07-10; the symmetric `tenant_mfa` arm closes the parallel hole (2026-07-14).
  Any strategy (`:attribute` or `:context`), including a `global?` block, satisfies the gate.
  See [ADR-0001](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0001-fail-closed-multitenancy.md).
- **A `false`-resolved tenant now fails closed.** `Resolver.resolve_tenant/2` rejected only
  `nil`/blank-string tenants; a `tenant_attribute` column holding boolean `false` or a
  `tenant_mfa` returning `false` resolved to `{:ok, false}`. Ash treats a falsy tenant as
  **no scoping** (neither force-set nor required), so the mirror write landed **unscoped**
  across tenants. `false` now returns `:tenant_required` like `nil` (2026-07-14).
- **Sink-selected actions can no longer bypass tenancy.** A new
  `ValidateActionMultitenancy` compile verifier rejects `multitenancy :bypass` / `:bypass_all`
  on the host's primary **read**, create, destroy, and the SCD2 close action of a multitenant
  resource — Ash would otherwise ignore the tenant the sink passes and mirror every tenant
  **unscoped** (and a `:bypass` read would let a `bulk_update`/`bulk_destroy` match and mutate
  another tenant's rows), despite a valid multitenancy block. `:enforce` and `:allow_global`
  remain permitted (2026-07-14).
- **The multitenancy discriminator column is now shape-checked.** Under `strategy :attribute`,
  `ValidateMultitenancy` rejects a `sensitive`-classified or binary-storage-typed multitenancy
  `attribute` — Ash force-sets it to the plaintext tenant and filters reads on it, so an
  encrypted/binary column would store/compare a mismatched value and **silently mis-scope**
  (reads return empty). AshCloak-encrypted attributes are already rejected by Ash's own verifier
  (2026-07-14).

## [0.2.0] - 2026-07-09

### Added

- **`ValidateTenantSource` compile-time verifier** — a resource declaring
  non-global Ash multitenancy must declare a `replicant` tenant source
  (`tenant_attribute` or `tenant_mfa`). Without one, every mirror write is
  attempted with `tenant: nil` and halts fail-closed (`:tenant_required`) at
  runtime; this gate moves that failure to build time. It is the converse of
  `ValidateMultitenancy` (which checks the shape of a declared discriminator).

### Fixed (closeout review, 2026-07-08 — `/review-autopilot --fix`)

- **Snapshot fails closed on an empty resolver index** — `handle_snapshot/3` and
  `handle_snapshot_complete/2` now share the `handle_transaction/2` fail-closed guard
  (a degenerate/misloaded index no longer silently drops a backfill while advancing
  the checkpoint).
- **`on_truncate :mirror` clears tenant-blind** — was a `TenantRequired` dead-end for
  non-global attribute-multitenant resources; now a quoted raw `DELETE` on the mirror
  table (matching the snapshot redo-safety clear).
- **Full telemetry contract** — the `[:ash_replicant, :snapshot, :batch]` /
  `[:snapshot, :complete]` events (previously never emitted), `:sink,:halted`
  `error_class`, and `:sink,:applied` `change_count` + `duration` measurements are now
  emitted (`change_count` counted single-pass).
- **`transaction?: false`** on the per-record upsert (the sink owns the outer
  transaction the action joins).

### Documented (closeout review)

- **Tenant-scoped source tables must be `REPLICA IDENTITY FULL`** — a tenant-scoped
  delete / PK-changing update resolves the tenant from `old_record`, which is key-only
  under the default replica identity (else the sink halts fail-closed
  `:tenant_required`). Documented in AGENTS Critical Rule 2, the `tenant_attribute`
  DSL doc, README, and usage-rules; locked by a key-only-`old_record` red-gate.

### Optimized (post-closeout, 2026-07-09)

- **Snapshot bulk path computes its reflection once per batch** — the non-tenant
  bulk upsert derives the `{skip, cloak, attribute-name}` reflection a single time
  (`Resolver.upsert_reflection/1` + `Resolver.upsert_input/2`) instead of re-deriving
  it per row; `attrs_for_upsert/2` is retained for single-record callers. Behavior
  unchanged (F13).
- **Delete path is a single atomic `bulk_destroy`** — `Apply.destroy_by_pk/3` issues
  one `DELETE ... WHERE pk` (`strategy: [:atomic, :stream]`, `transaction: false`)
  instead of read-then-destroy, falling back to per-record streaming when a host
  destroy action carries non-atomic changes. The nil-PK fail-closed guard, per-row
  tenant scoping, and idempotent-on-absent-row semantics are preserved (F14).

## [0.1.0] - 2026-07-08

First release: the complete Ash `Replicant.Sink` adapter with effect-once
semantics, fail-closed multitenancy, AshCloak integration, and compile-time
sensitive-column verification.

### Added

- **Ash resource extension** (`AshReplicant.Resource`) — a `replicant do ... end`
  DSL section for marking AshPostgres resources as CDC mirror targets. Options:
  `source_table`, `source_schema`, `tenant_attribute`, `tenant_mfa`, `sensitive`,
  `skip`, `on_truncate`, `on_schema_change`, `upsert_identity`.

- **Checkpoint macro** (`AshReplicant.Checkpoint`) — generates an AshPostgres
  resource backing the `ash_replicant_checkpoints` table (one row per slot,
  tracking the durable `commit_lsn` watermark). Bound to the host's repo and
  domain at compile time.

- **Sink-config macro** (`AshReplicant.Sink`) — generates a `Replicant.Sink`
  implementation with repo, domains, checkpoint resource, and `slot_name` baked in.
  The `slot_name` is the single source of truth for the replication slot (not a
  `start_link` option) and keys the resolver index.

- **Resource resolver** (`AshReplicant.Resolver`) — maps `{schema, table}` pairs
  to resources, built from the sink's domains. The index is cached in
  `:persistent_term` and accessed by the sink's transaction handler.

- **Sink action applier** (`AshReplicant.Apply`) — applies changes to mirror
  resources: upsert by PK, destroy, truncate per policy. Actions are the host's
  own resource actions; the sink invokes them with `authorize?: false` at the
  boundary (the host's Ash policies still guard those actions for application
  callers; the flag exempts only the sink's in-transaction mirror writes from
  re-gating). Tenant is passed per-row.

- **Compile-time verifiers** — enforce critical rules:
  - `ValidateSensitive`: each sensitive column maps to an AshCloak-encrypted
    attribute, a binary-storage attribute, or is skipped.
  - `ValidateMultitenancy`: a multitenant resource with a `tenant_attribute` has
    a plaintext, declared discriminator; the tenant is never classified or skipped.

- **Value-free error & telemetry boundaries** — sink failures and halt paths carry
  structure (error reason, table name, LSN) only. No row values, PKs, tenant names,
  or raw data appear in logs, errors, or telemetry. Column names are strings, never
  atoms.

- **Effect-once transaction model** — each `Replicant.Transaction` applies in one
  `Repo.transaction`: skip by commit-LSN watermark, apply rows, upsert checkpoint
  atomically. Failure rolls back; on resume, un-acked WAL re-streams and dedups
  against the durable checkpoint. Proven by crash-injection tests (loss = 0,
  effect-dup = 0).

- **Documentation** — `CLAUDE.md`, `AGENTS.md`, `README.md`, `CHANGELOG.md`,
  `usage-rules.md`, `CONTRIBUTING.md`, `LICENSE`, `NOTICE`; tracked charter at
  `docs/CHARTER.md`.

[Unreleased]: https://github.com/baselabs/ash_replicant/compare/baselabs_ash_replicant-v5.0.0...HEAD
[5.0.0]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v5.0.0
[4.1.0]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v4.1.0
[4.0.0]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v4.0.0
[3.0.1]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v3.0.1
[3.0.0]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v3.0.0
[2.1.0]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v2.1.0
[2.0.0]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v2.0.0
[1.7.0]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v1.7.0
[1.6.5]: https://github.com/baselabs/ash_replicant/tree/baselabs_ash_replicant-v1.6.5
[1.6.4]: https://github.com/baselabs/ash_replicant/tree/v1.6.4
[1.6.3]: https://github.com/baselabs/ash_replicant/tree/v1.6.3
[1.6.2]: https://github.com/baselabs/ash_replicant/tree/v1.6.2
[1.6.1]: https://github.com/baselabs/ash_replicant/tree/v1.6.1
[1.6.0]: https://github.com/baselabs/ash_replicant/tree/v1.6.0
[1.5.0]: https://github.com/baselabs/ash_replicant/tree/v1.5.0
[1.4.0]: https://github.com/baselabs/ash_replicant/tree/v1.4.0
[1.3.0]: https://github.com/baselabs/ash_replicant/tree/v1.3.0
[1.2.0]: https://github.com/baselabs/ash_replicant/tree/v1.2.0
[1.1.0]: https://github.com/baselabs/ash_replicant/tree/v1.1.0
[1.0.0]: https://github.com/baselabs/ash_replicant/tree/v1.0.0
[0.4.0]: https://github.com/baselabs/ash_replicant/tree/v0.4.0
[0.3.3]: https://github.com/baselabs/ash_replicant/commit/3b61d3a9ae553fb96ff26e9fcf581416af723843
[0.3.2]: https://github.com/baselabs/ash_replicant/tree/v0.3.2
[0.3.1]: https://github.com/baselabs/ash_replicant/tree/v0.3.1
[0.3.0]: https://github.com/baselabs/ash_replicant/tree/v0.3.0
[0.2.0]: https://github.com/baselabs/ash_replicant/tree/v0.2.0
[0.1.0]: https://github.com/baselabs/ash_replicant/tree/v0.1.0

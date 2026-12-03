<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# 2. Support Elixir 1.20.3/OTP 29 and an audit-clean Ash 3 line

Date: 2026-08-13

## Status

Accepted for the 1.0.0 release line. Amended September 29, October 11,
October 28, November 5, November 24, and December 3, 2026. The Ash security
floor is now `>= 3.39.0 and < 4.0.0-0`. Partly superseded by
[ADR-0027](0027-postgresql-server-support.md) for source support and qualification.

> **Dependency floor amendment (2026-12-02).** Postgrex is declared `~> 0.23` and
> Replicant `>= 4.0.0 and < 5.0.0-0`: see the
> [transport coordination decision](0005-replicant-coordination.md#amendment-2026-12-02).
> The [compatibility table](../../documentation/topics/about/compatibility.md)
> records the current locks. The Postgrex 0.22.4 statements below are the earlier floor.

> **Superseding CI substrate amendment (2026-11-21).** The historical database cell
> lists below are superseded by the checked BaseLabs platform engine and
> `.github/postgres-lanes.json`. Dependency-range checks, consumers, performance,
> drift reporting, and decoder destinations run the engine; declared upstream
> compatibility lanes cover every other supported major. One reader expands the
> matrices and qualification inventory, and one composite action owns password
> authentication, readiness, logs, and unconditional cleanup. Dependency selectors
> and published source/destination support remain unchanged.

## Context

The package previously declared Elixir `~> 1.15`, Ash `~> 3.11`, and
AshPostgres `~> 2.6`, while its release lock carried known Ash, Postgrex, and
ymlr advisories. Those broad requirements did not describe the runtime or
dependency graph being prepared for the stable release.

AshOnetime 0.6.0 is the project-owned idempotency mechanism for admitted local
auxiliary actions and the future logical-message actions that need replay guards.
It requires the Elixir 1.20 and current AshPostgres families. Live floor
resolution also established two stricter facts:

- Ash 3.31.1 is retired;
- Ash 3.31.2 has HIGH CVE-2026-67579.

Elixir requirement matching admits `4.0.0-rc.*` under `< 4.0.0`, so that upper
bound does not mean “Ash 3 only.”

## Decision

- The package requires Elixir `~> 1.20.3`. The repository and release evidence
  use Elixir 1.20.3 compiled for Erlang/OTP 29, with Erlang 29.0.5 in
  `.tool-versions`.
- Ash is declared as `>= 3.31.3 and < 4.0.0-0`. The lower bound excludes the
  known-vulnerable patches; the `-0` upper bound excludes every Ash 4
  prerelease.
- The release lock at the 1.0.0-rc decision point resolved Ash 3.31.3,
  AshPostgres 2.11.0, AshOnetime 0.6.0, EctoSQL 3.14.0, Postgrex 0.22.4,
  ymlr 5.1.6, and Replicant 1.2.3 (a point-in-time proof snapshot; patch
  versions drift with `mix.lock` — derive the current set from the lock,
  never from this sentence).
- Public dependency families are bounded with patch-qualified requirements for
  AshPostgres 2.11, AshOnetime 0.6, Replicant 1.x, Spark 2.7, Telemetry 1.4,
  Postgrex 0.22.4, and ymlr 5.1.6.
- `ASH_REPLICANT_ASH_VERSION` is a repository CI selector. Unset, empty, or
  `latest` publishes the public Ash range; an exact selector must be a semantic
  version inside that range. Invalid, vulnerable, and Ash 4 prerelease values
  fail while loading the Mix project.
- CI tests the exact floor and reviewed latest-compatible Ash 3.x lock from committed,
  reviewed locks, while a separate selector-free job proves the dependency
  requirement shipped in the package. Upstream-resolution workflows follow
  the infrastructure maintainers' binding dependency requirements.

AshOnetime supplements the checkpoint for an admitted local auxiliary action when
its claim, response, effect, mapped rows, and checkpoint share the destination
transaction. It will also support message idempotency when C1 implements those
actions. It does not replace the indefinitely durable commit-LSN checkpoint:
transaction admission, restart position, and checkpoint dedup remain one
destination transaction with the mirrored Ash actions. The accepted WAL profile
and nonce rejection are recorded in
[ADR-0006](0006-destination-transaction-boundary.md).

## Consequences

- Consumers of the stable line need Elixir 1.20.3/OTP 29-compatible deployment
  infrastructure and the current AshPostgres family.
- A known-vulnerable Ash patch cannot satisfy dependency resolution, even if it
  still satisfies AshOnetime's broader published requirement.
- Future compatible Ash 3 security releases can resolve without an
  AshReplicant release, but the floating CI cell detects behavior drift.
- Ash 4 requires a deliberate compatibility decision and a new package range;
  prereleases cannot enter through the current constraint.

The Replicant portion of this decision was amended by
[ADR-0005](0005-replicant-coordination.md): the public requirement is now
`>= 1.2.3 and < 2.0.0-0`, the release lock is 1.2.3, and CI exercises both the
exact 1.2.3 floor and the selector-free current lock.

The Ash, AshPostgres, and AshOnetime portions were amended September 22, 2026
to carry the AshOnetime 1.3 floor (1.3.2 published September 21, 2026): Ash is
declared `>= 3.33.4 and < 4.0.0-0`, AshPostgres `~> 2.13`, optional Igniter
`>= 0.8.4 and < 1.0.0-0`, and AshOnetime `>= 1.3.2 and < 2.0.0-0` (current
lock 1.3.2). AshSQL `>= 0.7.1` and Mint `>= 1.10.1` enter only as transitive
requirements of that floor, not as direct dependencies. The Elixir `~> 1.20.3`
requirement, the OTP 29 release evidence, and the selector/CI shape above are
unchanged; the exact-floors CI cell now proves Ash 3.33.4 and AshOnetime 1.3.2
together, and the selector-free metadata assertion checks the published
`ash_onetime` requirement alongside Ash and Replicant. Consumers additionally
pin Ash's string-length counting basis
(`config :ash, default_string_length_count: :codepoints`) in their own host
config — the library never mutates global Ash config.

The AshCloak portion was amended September 22, 2026 for security: AshCloak is
declared `>= 0.4.0 and < 1.0.0-0` (previous range `~> 0.1`, previous lock
0.3.1). Two advisories — EEF-CVE-2026-81319 (unsafe deserialization of
decrypted terms, node DoS) and EEF-CVE-2026-81322 (cloaked plaintext leak
through a non-sensitive action argument) — affect every AshCloak release
below 0.4.0 and are fixed only in 0.4.0, so a floor below 0.4.0 admits a
known-vulnerable dependency and the range now refuses to resolve to one.
ash_replicant itself owns no decrypt path (rule 1: writes route through the
host actions where AshCloak's before_action hook fires), so the fix rides the
host dependency, and the release contract pins the requirement in both the
local mix contract and the selector-free metadata assertion, each guarded by
a mutation probe that weakens the floor back to `~> 0.1`. The same amendment
moves the Replicant release lock to 1.2.4 within the unchanged
`>= 1.2.3 and < 2.0.0-0` requirement (the exact 1.2.3 floor cell keeps
proving the declared floor), and refreshes the development-only dialyxir and
ex_doc locks, which are not shipped in the package.

## Source support

[ADR-0027](0027-postgresql-server-support.md) defines the current source matrix
and activation floor. Earlier amendments below record past dependency and
server decisions.

## Amendment (2026-09-29): the Ash and Replicant floors move; the AshOnetime and Mint locks move

Four facts, all observed on 2026-09-28/29, move the floors:

- **Ash floor rises to `>= 3.33.11 and < 4.0.0-0`.** Every release in the
  advisory's affected range (`>= 2.17.15` and `< 3.33.11`) carries
  EEF-CVE-2026-93477; the exact-floors CI cell runs
  `mix deps.audit` against the resolved floor set, and that cell is red
  against the old 3.33.4 floor — the floor itself admitted a
  vulnerable patch, so the floor must rise with the advisory database.
- **Replicant floor and lock move to 1.3.0** (`>= 1.3.0 and < 2.0.0-0`).
  Replicant 1.3.0 changes the public `lsn_from_string/1` return shape
  (a deliberate minor-shipped contract change, its ADR-0008) and fixes
  silent casting corruption in 1.2.x (`interval[]` truncation,
  locale-dishonest `money`, truncated `timetz`); a mirror sink's value is
  its fidelity, so the floor guarantees the corrected casting contract.
  The sink does not call the changed function; the two
  test fixtures unwrap the new tuple (under the tuple shape one prior
  assertion passed vacuously — Elixir orders tuples above integers), and the
  only `lib/` change is the doctor's runtime requirement literals.
- **Replicant floor and lock move to 1.4.0** (`>= 1.4.0 and < 2.0.0-0`).
  Replicant 1.4 added the decoder option grammar this package now forwards
  (`decoder:` and its per-decoder keys, ADR-0026); the documented decoder
  contract — the `:decoder_unsupported` admission refusal, Replicant's own
  grammar and capability refusals — is only true of a 1.4 runtime, and a
  1.3.x resolution would silently drop forwarded options instead of
  validating them. No casting, checkpoint, or sink-callback changes ship in
  1.4 that the adapter calls directly (PG15+ delivery is byte-identical to
  1.3.0); the lock-only behaviors the adapter documents are the pre-PG15
  empty-transaction suppression and the every-decoder dropped-column halt,
  both transport-internal on the supported 16–18 matrix.
- **AshOnetime lock moves to 1.4.0** (requirement unchanged): the pre-peer
  claim lock closes the in-flight-retry double-spend window on
  external-effect message routes; no ash_replicant code depends on new API.
- **Mint lock moves to 1.11.0** (optional requirement unchanged):
  EEF-CVE-2026-91043 (HIGH), EEF-CVE-2026-92103, EEF-CVE-2026-94194.
- **Replicant lock moves to 1.4.1** (October 2, 2026; requirement unchanged
  at `>= 1.4.0 and < 2.0.0-0`): a transport patch — no public API additions,
  removals, or signature changes — whose four consumer-facing deltas were
  verified against its bytes with no impact here (RI-FULL column key flags
  uniform across decoders, consumed nowhere in this adapter; wal2json JSON
  numbers halting `:decode_failure`, unreachable under the
  transport-mandatory `numeric-data-types-as-string`; the wal2json
  schema-guard timer no longer stacking across reconnects; NULL columns as
  in-array nulls). The earlier "release lock is 1.2.3" sentence above is the
  ADR-0005-era amendment, superseded by the 1.4.0 floor move and this note.
- **Replicant lock moves to 1.4.2** (October 3, 2026; requirement unchanged
  at `>= 1.4.0 and < 2.0.0-0`; tar checksum `aa150113…8d56e` verified
  against the Hex release API before locking): a transport patch whose
  single library change — verified against the `v1.4.1…v1.4.2` bytes,
  `query_builder.ex` alone — admits PostgreSQL 9.6's two-part
  exported-snapshot name (`"%08X-%d"`) in `set_transaction_snapshot/1`
  alongside the 10+ three-part form, same character class, the
  string-literal guard intact. No adapter code calls that function
  (re-verified: zero references in `lib/`); the consumer-facing effect
  lands on the supported 9.6 plugin-decoder matrix (ADR-0026), where
  `snapshot: true` previously failed its back-fill (`:snapshot_failed` →
  `:snapshot_incomplete`, fail-closed, delivering nothing) and now
  completes. The floor deliberately stays 1.4.0: the broken slice is loud
  and fail-closed — not the silent-casting or advisory class of the 1.3.0
  and AshCloak floor moves above — and ADR-0026's same-day amendment
  records the delegated 9.6 snapshot evidence (upstream's connected leg)
  that now exists.
- **Replicant lock moves to 1.5.1** (November 17, 2026; requirement
  unchanged at `>= 1.4.0 and < 2.0.0-0`; tar checksum `a09c0a7b…bc869`
  matched against the Hex release API before locking; Telemetry 1.4.2 →
  1.4.3 moved with it). The drift report compares the reviewed lock with
  the newest compatible, non-retired release. 1.5.0 makes snapshots respect
  publication column lists and server row filters, so a snapshot delivers
  the same columns and rows the stream does; the adapter passes snapshot
  records through unchanged, so a host whose publication narrows columns or
  rows now gets that narrowing in its back-fill too. 1.5.0 also removed
  `QueryBuilder.table_columns/0` and widened `table_columns_for/1` rows to
  seven elements, which `AshReplicant.Coverage` calls; 1.5.1 restores both
  byte for byte, and 1.5.0 is retired on Hex for that reason. The floor
  stays 1.4.0 and 1.5.0 is not excluded, on the same ground as the 1.4.2
  note above: a host locked at 1.5.0 fails loudly and closed
  (`UndefinedFunctionError` at slot activation, nothing delivered), and Hex
  warns on the retired release.

## Evidence

- Package contract: `mix.exs`, `.tool-versions`, and `mix.lock`.
- Resolution assertion: `scripts/assert-dependency-version.sh` and the CI
  compatibility matrix.
- Security gates: `mix hex.audit` and `mix deps.audit`.
- Runtime gates: compile warnings-as-errors, the live PostgreSQL suite, and
  Dialyzer on the Elixir 1.20.3 PLT.

## Amendment (October 11, 2026): Ash security floor and release guards

Ash is now `>= 3.34.6 and < 4.0.0-0`. The OSV records
`EEF-CVE-2026-94201` and `EEF-CVE-2026-101028` identify fixed versions
3.34.3 and 3.34.6, respectively. The former covers atom-table exhaustion
with `unsafe_to_atom?`; the latter covers related-resource read-policy
bypass in counts, existence checks, and aggregates. The Spark requirement
stays `~> 2.7.0`; Ash makes its effective floor 2.7.6.

OBSERVED: the lock refresh with exact Ash 3.34.6 and AshOnetime 1.5.0
selectors resolved those versions and Spark 2.7.6.
AshPostgres and AshSql then moved to their newest compatible releases,
2.14.5 and 0.8.1. The public
AshPostgres requirement stays `~> 2.13`. OBSERVED in CI run
38144078614: once the latest-compatible cell floated AshPostgres to
2.14.5, its generator demanded the ash-functions version 7 migration,
and AshPostgres 2.13.1 cannot read a version 7 extension snapshot
(`FunctionClauseError` in `AshFunctions.install/2`). One committed
snapshot cannot satisfy both generators, so the lock follows the newest
release and the test repository carries that migration. The final lock
diff is:

| Package | Before | After |
| --- | --- | --- |
| ash | 3.33.11 | 3.34.6 |
| spark | 2.7.3 | 2.7.6 |
| ash_onetime | 1.4.0 | 1.5.0 |
| ash_postgres | 2.13.1 | 2.14.5 |
| ash_sql | 0.7.6 | 0.8.1 |
| ex_ast | 0.13.1 | 0.16.0 |
| finch | 0.23.0 | 0.24.0 |
| req | 0.7.4 | 0.7.5 |
| sourceror | 1.12.3 | 1.12.4 |

Qualification fetches both exact-floors and latest-compatible from their
committed, reviewed locks with `mix deps.get --check-locked`. Version assertions
check those locks against their requirements without querying newest releases.
New upstream releases do not change those lock-version assertions.

The separate `drift-report.yml` runs daily or by dispatch on the default branch,
refusing every other ref before checkout. Five independent newest-release checks
compare the latest-compatible lock with non-retired stable Ash, Replicant,
AshOnetime, AshPostgres, and Spark releases within their public requirements.
The report also removes the runner's copied lock and resolves fresh within
`mix.exs` requirements, prints every resolved version against the committed lock,
runs both audits, compiles with warnings as errors, and exercises the full live
suite and explicit integration discovery on qualification's pinned PostgreSQL 16.
Report steps continue after earlier report failures, after ref and runtime
admission. Only this workflow may resolve the repository upstream. It has only
`contents: read`, no secret or environment, no cache, and no `qualified` job.
It reports what upstream releases do and decides nothing: a reviewed lock refresh
must still pass qualification before admission. Qualification's contract checks
and mutations enforce this separation, including the unnamed `qualified` verdict
job whose id alone supplies the landing check name.

### Ash-bump contract inspection

OBSERVED: the CONTRIBUTING grep procedure ran against this clone's
`deps/ash` 3.34.6 and `deps/ash_onetime` 1.5.0:

- `grep -rn "return_notifications" deps/ash/lib/ash/actions/ | head`
  returned the destroy bulk paths at lines 20, 102, 476, 542, 565, 1118,
  1250, 1277, 1324, and 1925. Inspection of
  `actions/helpers/bulk.ex:176-194` confirms returned notifications are
  collected rather than dispatched; `ash.ex:501-503` keeps the bulk
  `notify?` default false.
- `grep -rn "notify?" deps/ash/lib/ash/actions/destroy/bulk.ex | head`
  returned the collection/dispatch paths, including line 21, where
  `return_notifications?` enables collection.
- `grep -n "implements_load?" deps/ash/lib/ash/notifier/notifier.ex`
  returned lines 96, 148, 229, and 259. The builder and extraction paths
  still derive notifier dependencies before dispatch.
- `grep -n "need_notifications?" deps/ash/lib/ash/actions/create/bulk.ex | head`
  returned lines 1641, 1651, 1692, 1712, and 1764. Returning notifications
  still preserves the dependency pre-load.
- The previous procedure's `bulk_create`/`index` grep in
  `changeset/changeset.ex` returned no lines. A positive probe in
  `actions/create/bulk.ex` found the actual producer at line 894:
  `Ash.Changeset.put_context(:bulk_create, %{index: index, ref: make_ref()})`.
  Consumers at lines 577, 609, 620, and 1076 still read
  `changeset.context.bulk_create.index`. CONTRIBUTING now probes the
  producer's file. The pinned key shape did not change.
- `grep -n "replay" deps/ash_onetime/lib/ash_onetime/change.ex | head`
  returned the replay branch at lines 60-63 and completion at lines 82-84.
  The replay branch sets the stored result, and completion discards its
  notifications. Both the original 1.4.0 tarball and 1.5.0's transformer
  reject notifiers on protected CRUD actions at lines 950-966. The message
  call-site witness therefore drives a real Postgres create directly;
  admissible protected message actions retain the separate compile guard.

These observations retain ADR-0010's pinned dispatch, pre-load, ordinal,
and replay facts; no ADR-0010 amendment is required. Live witnesses cover
notification dispatch and delete effects across primary key types. Bulk
witnesses also require the real notifier dependency calculation to run.
Removing collection suppresses retirement's calculation. Provenance's
`return_records?: true` preserves its calculation even without collection;
its witness additionally traces the real Ash call's collection option.
Checkpoint writes inside a Repo transaction can defer dispatch, so those
witnesses likewise observe collection without replacing Ash or the database.

The shared Hex action qualifies the selector-free package from the committed
lock, verifies its `.github/hex-packages.json` declaration and carries the
package and docs archives into publication by full release commit. The
`fresh-consumer` qualification job consumes that artifact against its own
logical-WAL PostgreSQL. It audits the freshly resolved consumer lock from the
repository's dev environment, where `mix_audit` is declared, and runs Hex's
audit inside the consumer.

## Amendment (October 28, 2026): Ash security floor 3.37.2 and AshPostgres 2.15.2 lock

Ash is now `>= 3.37.2 and < 4.0.0-0`. The OSV records
`EEF-CVE-2026-96581` (HIGH: a primary-key upsert ignores attribute
multitenancy, so one tenant can read, overwrite, and take over another
tenant's records) and `EEF-CVE-2026-114214` (a through relationship loaded
with a limit of 1 ignores the through path) list fixed versions 3.37.2 and
3.37.1. The exact-floors CI cell, the doctor's runtime requirement, and the
release contract move to 3.37.2 together. The Spark requirement stays
`~> 2.7.0`; Ash 3.37.2 still requires Spark `>= 2.7.6`.

The lock also moves AshPostgres 2.14.5 to 2.15.2 and AshSql 0.8.1 to 0.8.4.
AshPostgres 2.14.5 is retired and carries `EEF-CVE-2026-115627` and
`EEF-CVE-2026-115635` (attribute multitenancy ignored on many-to-many and
through joins, and on skipped upserts with `return_skipped_upsert?`), both
fixed in 2.15.2, which requires AshSql `>= 0.8.4` and Ash `>= 3.37.1`. The
public AshPostgres requirement stays `~> 2.13`: no CI lane installs its
minimum, and the lock carries the fixed release.

OBSERVED: the lock refresh moved exactly those three packages; Spark stayed at
2.7.6:

| Package | Before | After |
| --- | --- | --- |
| ash | 3.34.6 | 3.37.2 |
| ash_postgres | 2.14.5 | 2.15.2 |
| ash_sql | 0.8.1 | 0.8.4 |

OBSERVED: `mix hex.audit` at the new lock reports only the ignored Cloak
advisory `EEF-CVE-2026-95105`, which still has no fixed release (Hex's
newest Cloak is 1.1.4). `scripts/test-migration-drift-gate.sh` reports no
pending generation under AshPostgres 2.15.2.

OBSERVED: the CONTRIBUTING Ash-bump grep procedure ran against `deps/ash`
3.37.2 and `deps/ash_onetime` 1.5.0. Bulk destroy still sets `notify?` when
`return_notifications?` is set (`actions/destroy/bulk.ex:21-22`);
`Ash.Actions.Helpers.Bulk.return_notifications_or_notify/2` (lines 244-256)
returns collected notifications rather than dispatching them; the bulk
`notify?` default stays false (`ash.ex:541-543`). `implements_load?` still
gates the notifier pre-load (`notifier/notifier.ex` lines 96, 148, 229, 259)
and `need_notifications?` still preserves it in `actions/create/bulk.ex`
(lines 1656-1779). The ordinal producer is
`Ash.Changeset.put_context(:bulk_create, %{index: index, ref: make_ref()})`
at line 894, with consumers reading `changeset.context.bulk_create.index`.
AshOnetime is unchanged. ADR-0010's pinned facts hold; no ADR-0010
amendment is required.

## Amendment (November 5, 2026): Ash floor 3.37.3 for the fixed AshSql

Ash is now `>= 3.37.3 and < 4.0.0-0`. Hex retired every AshSql below 0.8.6
for an Ecto query cache issue, and AshSql 0.8.8 requires Ash `>= 3.37.3`, so
the old floor could only resolve with a retired AshSql. The exact-floors CI
cell, the doctor's runtime requirement and the release contract move to
3.37.3 together, as in the October 28 amendment.

OBSERVED: the lock refresh moved ash
3.37.2 → 3.37.3, ash_sql 0.8.4 → 0.8.8, ecto 3.14.2 → 3.14.3
(`EEF-CVE-2026-118391`), spark 2.7.6 → 2.7.9, igniter 0.8.4 → 0.8.5 and their
tooling (crux, nimble_options, sourceror, spitfire, splode). Ash 3.37.3 still
requires Spark `~> 2.7 and >= 2.7.6`, so the Spark requirement stays `~> 2.7.0`.
`mix hex.audit` at the new lock reports only the ignored Cloak advisory.


## Amendment (November 23, 2026): one declaration per public requirement

Each public dependency requirement is declared once, as a module attribute in
`mix.exs` (for example `@postgrex_requirement "~> 0.23"`), and `deps/0` names
that attribute. No other file repeats a range. `AshReplicant.DependencyRequirements.read!/1`
reads `mix.exs` as source, without evaluating Mix, accepts only the attribute form
for public dependencies, and derives the public set from it. Everything that needs
a range reads it from there: the doctor embeds the ranges at compile time
(`@external_resource` on `mix.exs`), `scripts/dependency-requirements.exs` and
`scripts/dependency_lanes.exs` derive the exact-floors, current-lock and
latest-compatible CI cells (replacing `.github/dependency-lanes.json`), and the
release contract compares the declared names with the package in both directions.

Because the lane reader now needs an Elixir runtime, only the BEAM-equipped
`postgres-lanes` job runs it; the qualification inventory reaches the runtime-free
`qualified` verdict as the reusable workflow's `checks` output (`EXPECTED_CHECKS`).

OBSERVED: CI run 45177573854 on b2ec13a, 14 of 14 jobs successful including
`qualified`.

## Amendment (November 24, 2026): Ash 3.38.1 and DBConnection 2.10.3 security floors

Ash is now `>= 3.38.1 and < 4.0.0-0`. Ash 3.38.0 fixes unsafe decoding of
keyset cursors (GHSA-m5v6-3qwf-6w9r), and 3.38.1 fixes storage casting
applied to keyword input (GHSA-rwmx-99mc-qr2x).
[OSV EEF-CVE-2026-124283](https://osv.dev/vulnerability/EEF-CVE-2026-124283)
and [OSV EEF-CVE-2026-120299](https://osv.dev/vulnerability/EEF-CVE-2026-120299).

The public floor in `mix.exs`, the exact-floors CI cell, the doctor's
runtime requirement, and the release contract move together. The current
and exact-floors locks move Ash from 3.37.3 to 3.38.1. The latest-compatible
lock moves Ash from 3.37.7 to 3.38.1. The requirements in the Ash Hex
tarball match those in the previous locks, including the effective Spark
floor of 2.7.6, and each lock already satisfies them.

DBConnection is declared `>= 2.10.3 and < 3.0.0-0` because the doctor
uses `DBConnection.ConnectionError` directly. Its floor excludes the affected
versions from consumer resolution, and the doctor applies the same requirement
to the loaded version. All three locks move from 2.10.2 to 2.10.3. [OSV EEF-CVE-2026-133555](https://osv.dev/vulnerability/EEF-CVE-2026-133555).

The release inspector compares the built Hex archive's dependency metadata
with `mix.exs` and requires DBConnection to be a mandatory Hex dependency.

All 14 qualification jobs passed for the AshReplicant 1.6.5 candidate
`3d4becff98807f92c43a378f2bc38459bed85848`, including `qualified`. CI verified
locked fetches, both dependency audits, archive inspection, and a fresh
consumer. The archive job ran the publication workflow's changelog check
against the built Hex package and confirmed that it refused a copy with an
entry under Unreleased.
[Qualification run 45480922218](https://github.com/baselabs/ash_replicant/actions/runs/45480922218).

## Amendment (December 3, 2026): Ash security floor 3.39.0

Ash is now `>= 3.39.0 and < 4.0.0-0`. Ash 3.39.0 fixes
[negative runtime policy checks](https://osv.dev/vulnerability/EEF-CVE-2026-126333),
[runtime policy checks with missing attributes](https://osv.dev/vulnerability/EEF-CVE-2026-135701),
and [related-record policies in atomic bulk updates and destroys](https://osv.dev/vulnerability/EEF-CVE-2026-137159).

The public requirement in `mix.exs` changes the exact-floors CI selector
and the doctor's runtime version check. The Hex metadata and release
contract require the same floor. The current, exact-floors, and
latest-compatible locks move Ash from 3.38.1 to 3.39.0.

<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Pipeline admission and census

Configure source selection, transport options, and the invariant census
that runs for each admitted pipeline.

## Start options

- `:sink`. The sink module (required).
- `:connection`. Postgrex connection options (required). Point at a standby or
  replica to avoid load on the primary.
- `:publication`. Required Postgres publication name or list for pgoutput.
- `:source_identity`. Expected actual replication-session identity (required),
  containing nonempty `:system_identifier` and `:database` strings. A mismatch
  rejects the session before checkpoint lookup with a value-free structural error.
- `:go_forward_only`. Passed to `Replicant.start_link/1`.
- `:snapshot`. `false` disables snapshots, `true` selects Replicant's v1
  snapshot, and `[mode: :incremental, chunk_rows: n, max_pending_chunks: n]`
  selects sink-owned incremental backfill. Both modes are physically effect-once
  for resources declaring `snapshot_provenance true` (ADR-0017); incremental
  activation requires every mapped resource to opt in.
- `:streaming`, `:max_inflight_lag`, `:max_command_retries`, and `:failover`.
  passed through unchanged to Replicant.
- `:decoder` and `:replication_sets`. select `:pgoutput` (the default)
  or `:pglogical`. The latter requires replication set names. An unsupported
  decoder or missing or malformed table-set option returns
  `{:error, :config_invalid}` at start and invalidates preflight.
  Replicant validates decoder capabilities. For example, `messages:`,
  `streaming:`, and `failover:` on pglogical are refused with
  `{:error, :decoder_capability_unsupported}`. The adapter uses each
  decoder's table set for coverage, checkpoint contracts, and doctor.
- `:census`. Continuous invariant checks owned by the `PipelineOwner`. Closed
  keys: `enabled?` (default `true`), `interval_ms` (default `60_000`),
  `jitter_ratio` (default `0.1`), `timeout_ms` (default `10_000`), and
  `max_consecutive_faults` (default `3`). Unknown keys/types and out-of-range
  bounds reject activation with `:census_options_invalid`. Exact bounds are
  `interval_ms: 50..86_400_000`, `jitter_ratio: 0.0..0.5`,
  `timeout_ms: 1..60_000`, and `max_consecutive_faults: 1..1_000`.

## Continuous invariant census

The owner schedules one jittered census only after the previous run has
finished or timed out. One owner never overlaps census work.

A run enters through the same admitted callback guard as
delivery, including owner-liveness checks and dynamic-Repo pinning, then checks
the live destination generation, rebuilt source contract, bound checkpoint and
its fingerprint, and full source coverage. Coverage includes publication or
replication-set membership, column mappings and types, and replica identity.

Any drift halts the temporary pipeline immediately and freezes checkpoint
advance. Source and Repo faults and checker timeouts count as failures.

A healthy run resets the counter. Reaching the configured consecutive fault
budget halts with `:census_unverifiable`. Census telemetry carries only `slot_name`,
the structural check `kind`, and a frozen reason atom. It never carries contract
bytes, source identity values, row values, tenants, message prefixes, or client
exception text.

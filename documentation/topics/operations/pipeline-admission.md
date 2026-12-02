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
- `:go_forward_only`. Set to `true` to start without backfill. All other values,
  including `nil` and `:disabled`, disable go-forward startup.
- `:snapshot`. `false` disables snapshots, `true` selects Replicant's v1
  snapshot, and `[mode: :incremental, chunk_rows: n, max_pending_chunks: n]`
  selects sink-owned incremental backfill. Both modes are physically effect-once
  for resources declaring `snapshot_provenance true` (ADR-0017); incremental
  activation requires every mapped resource to opt in.
- `:streaming`, `:max_command_retries`, and `:failover`. Passed through to Replicant.
- `:max_inflight_lag`. Queued replication payload budget in bytes (default 64 MiB).
  Replicant pauses intake at its queue watermarks and resumes as the assembler
  drains. The same setting separately bounds retained transaction and batch
  payload. Monitor PostgreSQL WAL retention independently.
- `:receive_timeout`. Enable recovery from receive silence during unpaused streaming
  with an integer from 2 to 4,294,967,295 milliseconds. Defaults to `:infinity` (off).
  The effective deadline can increase based on the source session's
  `wal_sender_timeout`. See the
  [Replicant receive watchdog guide](https://hexdocs.pm/replicant/4.0.0/recover.html#recover-a-silent-stream).
- `:decoder` and `:replication_sets`. select `:pgoutput` (the default)
  or `:pglogical`. The latter requires replication set names. An unsupported
  decoder or missing or malformed table-set option returns
  `{:error, :config_invalid}` at start and invalidates preflight.
  Replicant validates decoder capabilities. For example, `messages:`,
  `streaming:`, and `failover:` on pglogical are refused with
  `{:error, :decoder_capability_unsupported}`. The adapter uses each
  decoder's table set for coverage, checkpoint contracts, and doctor.
- `:origin`. Stream all origins with `:any`, or only locally originated changes
  with `:none`. Omit the option to use the decoder's historical default.
  See [replication origin filtering](#replication-origin-filtering).
- `:census`. Continuous invariant checks owned by the `PipelineOwner`. Closed
  keys: `enabled?` (default `true`), `interval_ms` (default `60_000`),
  `jitter_ratio` (default `0.1`), `timeout_ms` (default `10_000`), and
  `max_consecutive_faults` (default `3`). Unknown keys/types and out-of-range
  bounds reject activation with `:census_options_invalid`. Exact bounds are
  `interval_ms: 50..86_400_000`, `jitter_ratio: 0.0..0.5`,
  `timeout_ms: 1..60_000`, and `max_consecutive_faults: 1..1_000`.

## Replication origin filtering

Set `origin:` in `AshReplicant.start_link/1` or in the generated pipeline's
application configuration. The source output plugin filters the WAL stream
and, for pgoutput, logical-decoding messages.

| Decoder | Default when omitted | Source requirement for `:none` |
|---|---|---|
| pgoutput | All origins (`:any`) | PostgreSQL 16 or later |
| pglogical | Local changes (`:none`) | Any supported source release |

On PostgreSQL 15, pgoutput with `origin: :none` fails preflight and activation
with `:origin_unsupported` before checkpoint binding. A snapshot seeds current
table state, which can include rows written by other origins.

The checkpoint records the effective mode. AshReplicant verifies it on reconnect. Switching between omission and the decoder's default keeps
the same contract. For a different policy, follow the
[origin mode cutover](../../how-to/upgrade.md#change-the-replication-origin-mode).

## Transport events

Replicant emits `[:replicant, :connection, :paused]` and `:resumed` as intake crosses
the queue watermarks. Alert on `[:replicant, :connection, :stalled]` for queued work
that has made no progress for five seconds. Retained payload exhaustion emits
`[:replicant, :buffer, :exhausted]` and halts with `:buffer_limit_exceeded`.
The `[:replicant, :connection, :disconnected]` event carries empty measurements
and metadata.

The receive watchdog uses `[:replicant, :connection, :health]`, `:receive_timeout`,
and `:slot_release_wait` for probes, missed reply deadlines, and waits for the slot
after a watchdog reconnect. See the
[Replicant event reference](https://hexdocs.pm/replicant/4.0.0/Replicant.Telemetry.html)
for measurements and metadata.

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
An unbound checkpoint observed before the first bind leaves the pipeline
catching up. An unbound checkpoint observed after that bind counts as a failure.

A healthy run resets the counter. Reaching the configured consecutive fault
budget halts with `:census_unverifiable`. Census telemetry carries only `slot_name`,
the structural check `kind`, and a frozen reason atom. It never carries contract
bytes, source identity values, row values, tenants, message prefixes, or client
exception text.

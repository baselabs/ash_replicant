<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Route logical messages

Route PostgreSQL logical-decoding messages to protected Ash create actions
and configure retention and digest keys for safe replay.

`pg_logical_emit_message` output routes by prefix to host create actions
([ADR-0015](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0015-logical-message-effects.md)):

```elixir
use AshReplicant.Sink,
  repo: MyApp.Repo,
  domains: [MyApp.Shop, MyApp.Messaging],
  checkpoint_resource: MyApp.ReplicantCheckpoint,
  slot_name: "shop_orders",
  message_routes: [{"mail", MyApp.MailOutbox, :record}],
  ignored_message_prefixes: ["telemetry_noise"],
  recovery_horizon: {24, :hour}
```

Enable logical messages by declaring routes or ignored prefixes. The pipeline
sets `messages: true` for the sink. See [append-log message routes](append-log.md#operation-shapes)
for the append action contract.

## Configure state-mirror routes

- Every routed action is a `:create` action carrying the closed AshOnetime
  message profile: `strategy :idempotency`, `fail_closed` store, the private
  `operation_key` / `content_digest` arguments, an accepted `content` string
  attribute, `fingerprint(arguments: [:content_digest])`, and a declared
  positive `retention`. An optional `external_effect` module (three-state
  recovery) is admitted on message routes. Use idempotency for WAL re-delivery.
- Set `:ash_replicant, :message_digest_keys` (list of `{version, key}` with
  unique positive versions and keys ≥ 16 bytes). The active version (highest)
  mints new digests; RETAIN the old versions through the claim/recovery
  lifetime. Re-delivery replays through them after rotation.
- Declare `recovery_horizon: {count, unit}` (required whenever
  `message_routes` is non-empty on a state-mirror sink). Append-log routes deduplicate by event
  identity. A state-mirror route's retention must cover the replay window.
  Otherwise activation refuses
  `:retention_below_recovery_horizon`
  ([ADR-0022](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0022-recovery-horizon-and-typed-telemetry.md)).
- Set `:ash_replicant, :horizon_provenance_keys` (the same `{version, key}`
  shape) before starting a state-mirror sink with message routes. These keys authenticate the checkpoint's digest-key witness. Retiring a message
  digest key version is safe only once `max(route retention)` has elapsed
  since it was last observed in the configured set. Earlier removal halts with
  `:digest_key_horizon_violated` instead of silently blocking replays.
- A **transactional** message rides its transaction, interleaved with the row
  changes by ordinal. A **standalone** message applies effect + claim +
  watermark in one destination transaction (local route) or through recovery
  with the watermark advancing only after finalized/replayed success (external
  route). An unknown prefix halts the pipeline fail-closed
  (`:message_prefix_unmapped`); an ignored prefix acknowledges with no effect.
- **External-route concurrent retries:** the claim row is
  taken `FOR UPDATE` before any peer call, so an honest same-key retry racing
  an in-flight execute waits and replays, or returns `:request_in_progress`
  (terminal for that attempt) when the configured lock wait expires
  (`external_lock_timeout_ms`, default 2000 ms). Treat that code as
  wait-or-retry, like the pre-existing concurrent-retry semantics. The watermark advances only after finalized/replayed
  success.

See [recovery horizons](../operations/recovery-horizons.md) for key retention and alerts.

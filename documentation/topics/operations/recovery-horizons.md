<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Telemetry and recovery horizons

Monitor a running sink and keep the WAL, claims, and digest keys needed
to resume after an outage.

Telemetry accepts only typed, allowlisted metadata and measurements:
`count`, `change_count`, `duration`, and `byte_size`. See
`AshReplicant.Telemetry.emitted_event_names/0` for the event inventory and
`AshReplicant.Telemetry` for the metrics and OpenTelemetry examples.

Set `recovery_horizon:` on a state mirror with message routes. Every
route's AshOnetime claim retention must cover the declared replay window.

```elixir
use AshReplicant.Sink,
  ...,
  message_routes: [{"mail", MyApp.MailOutbox, :record}],
  recovery_horizon: {24, :hour}
```

Activation refuses `:retention_below_recovery_horizon` when a route's
claim would expire during the declared replay window.

The checkpoint's authenticated `digest_key_state` records the most recently
observed digest key versions. Configure `:ash_replicant, :horizon_provenance_keys`
as a list of `{version, key}` pairs with keys of at least 16 bytes. Removing a
digest key before its claim retention window expires halts with
`:digest_key_horizon_violated`.

## Retention signals

| Signal | Meaning | Operator action |
|---|---|---|
| `[:ash_replicant, :retention, :at_risk]` (`kind: :wal_unreserved` or `:wal_exhausted`) | The slot's WAL retention is being consumed while the pipeline runs. The recoverable WAL window shrinks | Find the lag (`mix ash_replicant.doctor`), resume or scale the sink before WAL is dropped |
| `{:halted, :source_wal_lost}` (census drift) | The slot no longer retains the WAL the checkpoint needs. Recovery through the slot is impossible | Restore the source from backup or re-snapshot; the slot cannot be resumed |
| activation refusal `:retention_horizon_crossed` | The pipeline was down longer than the shortest claim retention while the slot still had the WAL. Re-delivery would re-execute standalone messages | Reconcile the affected message routes (inspect for duplicates), then raise retention or restart with a fresh checkpoint decision |
| `{:halted, :digest_key_horizon_violated}` / `{:misconfigured, :digest_key_horizon_violated}` | A message-digest key version was removed while claims minted under it could still be re-delivered | Restore the removed key version to config, let the pipeline replay, retire it only past the retention horizon |
| `{:misconfigured, :retention_below_recovery_horizon}` (activation/doctor) | A route's declared retention is shorter than the declared horizon | Raise the route's `retention({count, unit})` or lower `recovery_horizon` |

A running census emits the at-risk event. For a halted pipeline, schedule
`mix ash_replicant.doctor` externally and monitor its `:slot_retention` and
`:retention_horizon` checks.

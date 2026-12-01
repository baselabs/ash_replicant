<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Runtime status and lifecycle tombstones

Read the node-local pipeline status and understand what remains recorded
when a generation halts or stops.

```elixir
AshReplicant.status(MyApp.Replicant.Sink)
#=> :healthy | :catching_up | {:halted, reason} | {:misconfigured, reason} | :not_started
```

| Status | Meaning |
|---|---|
| `:healthy` | The owner and pipeline are live, the enabled census last passed, and no snapshot is in progress. |
| `:catching_up` | The generation is starting, backfilling or streaming with a disabled, pending, or temporarily faulting census. |
| `{:halted, reason}` | Delivery stopped. Use the reason to determine the recovery action. |
| `{:misconfigured, reason}` | Admission halted because of a configuration or contract fault. |
| `:not_started` | No active generation or fault tombstone is visible. An explicit stop also maps to this status. |

Status is derived from the live owner, the node-local generation, and
the latest terminal record. A dead owner reports `{:halted, :owner_lost}`.
`AshReplicant.Status.derive/2` exposes the underlying generation lifecycle:
`:activating`, `:ready`, `:degraded`, `:halted`, `:stopped`, and
`:superseded`.

## Tombstones

The sink keeps the latest terminal cause per slot. A tombstone contains a
closed reason, class, and timestamp. Callback failures record the scrubbed
reason, census halts record the census reason, explicit stops record
`:operator_stopped`, and unexplained pipeline terminations record
`:pipeline_terminated`.

The node-local record takes precedence over the owner's status after a halt
decision. If the checkpoint row exists, the library also records the cause in
`terminal_cause`, `terminal_class`, and `terminal_at`. A successful bind or
checkpoint advance clears the durable record. An application shutdown writes
no tombstone.

The bounded durable write emits
`[:ash_replicant, :status, :tombstone_write_attempted]` before destination
work, including when the row is absent and the write is skipped. If the
destination write fails, it emits
`[:ash_replicant, :status, :tombstone_write_failed]`. A node restart can lose
the local record and leave the slot at `:not_started`.

See the [recovery matrix](../../how-to/recover.md) for operator actions.

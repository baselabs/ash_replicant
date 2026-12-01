<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Source-bound checkpoints

Understand what the checkpoint stores, how a source binds to a slot,
and how to recover a watermark after a change to the source.

The checkpoint key is `(source_system_id, source_database, slot_name)`.
The source fields come from the actual replication session. The row also
stores the session timeline, the contract manifest, and its fingerprint.
See [ADR-0007](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0007-source-bound-checkpoint-effect-once.md).

On each connection, the sink binds the row under the per-slot lease before
using the checkpoint. A foreign source on the same slot, a changed timeline,
a watermark ahead of the source's WAL flush position, or an incompatible
contract halts the pipeline. The halt emits a value-free
`[:ash_replicant, :checkpoint, :conflict]` event.

New relations, columns, and ignores can extend the manifest atomically while
preserving the watermark. Removing or changing a recorded entry halts
delivery. Examples include changing a column target or type, changing the
tenant source, removing a skip, or changing the publication or decoder.

## Recover the watermark

Stop the pipeline before operating on the durable checkpoint.

- Use `AshReplicant.adopt_checkpoint/3` with the sink, source identity, and
  preserved legacy commit LSN. The operation is idempotent and refuses a
  slot bound to a different identity.
- Use `AshReplicant.reset_checkpoint/2` with the sink and source identity to
  delete a bound row when deliberately changing identity or contract. Reset
  accepts re-delivery or re-snapshot. For SCD2, pair it with a full
  re-snapshot because WAL replay alone can try to close already closed versions.
- Use `AshReplicant.acknowledge_checkpoint_timeline/3` with the sink,
  source identity, and timeline ID after a same-primary restart that
  replays the old WAL. The operation preserves the watermark. If continuity
  after a promotion or fork is unprovable, reset and take a full snapshot.

Resolve the cause before an explicit restart. See the
[recovery matrix](../../how-to/recover.md) for the actions available for each
halt.

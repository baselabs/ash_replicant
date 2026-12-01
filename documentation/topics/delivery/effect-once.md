<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Effect-once delivery

Use this guide to reason about transaction replay, host action effects, and
checkpoint advancement.

The sink applies each committed transaction in one `Repo.transaction`.

1. Skip changes with a `commit_lsn` at or below the locked checkpoint.
2. Apply row changes through the admitted destination actions. Apply
   truncates according to the resource's configured policy.
3. Upsert the checkpoint in that same transaction.

A change or checkpoint failure rolls back the transaction. Replicant waits
for sink success before acknowledging WAL. Unacknowledged WAL streams again
on resume, and the checkpoint lets the sink skip previously committed work.

With `batch_delivery` enabled, `handle_batch/1` applies the entire flushed
batch in one destination transaction and writes its trailing watermark once.
The same [destination boundary](destination-boundary.md) applies to every
delivery. [Snapshot provenance](../resources/snapshot-provenance.md)
describes the separate retry guarantee for copied rows.

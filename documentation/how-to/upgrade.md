<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Upgrade AshReplicant

Use this guide to migrate existing checkpoint and sink declarations. Back up
the destination before changing a deployed pipeline.

## Upgrade to 5.0

Resolve dependencies using the [compatibility table](../topics/about/compatibility.md).
Replicant rejects unknown or duplicate keys in the nested `snapshot:`,
`batch_delivery:`, `streaming:`, and `streaming[:spill]` settings. Keep one
entry per supported key. AshReplicant still treats `nil` and `:disabled` as
`false` for `go_forward_only:`. For direct calls to Replicant, follow its
[start option migration](https://hexdocs.pm/replicant/4.0.0/upgrade.html#correct-start-options).

## Upgrade to 3.0

Remove unknown or duplicate options from `AshReplicant.start_link/1`,
`use AshReplicant.Sink`, and `use AshReplicant.Pipeline`. Give the pipeline its
required `:sink` and `:otp_app`. Verify scalar and array column mappings in
preflight. For tenantless truncate or append-frontier SQL, use a target that
admits tenantless access. Use `publication:` for pgoutput or `replication_sets:` with
`decoder: :pglogical`.

Check the [compatibility matrix](../topics/about/compatibility.md)
before upgrading the source or destination server.

## Change the replication origin mode

Changing the effective mode changes the checkpoint contract. A resume with a
different mode halts before streaming. Check
[the decoder defaults](../topics/operations/pipeline-admission.md#replication-origin-filtering)
to determine whether your settings change the policy.

1. Stop the pipeline on all nodes. Record the durable checkpoint and the slot's
   confirmed flush LSN.
2. Reconcile the destination against the new policy at a verified cutover or
   reseed a state mirror from a fresh snapshot. Widening from `:none` to `:any`
   cannot recover changes the source filtered and the slot acknowledged.
   Recover missing append-log history from retained records.
3. After establishing the cutover, use `AshReplicant.reset_checkpoint/2` to
   clear the old binding before activating the new policy. A reset permits a
   fresh bind and can permit re-delivery. For a reseed, use a fresh source slot
   and a full snapshot. Pair any reset of an SCD2 mirror with a full snapshot.

## Upgrading from the slot-only checkpoint

AshReplicant 0.4.0 checkpoints contain only the slot name as identity.
Use `mix ash_replicant.upgrade 0.4.0 1.0.0`. The upgrader never infers ownership
from a slot-only row. The supported transition is exactly `0.4.0 -> 1.0.0`; use the
package task, not a hand-written capture/delete/adopt sequence.

Before changing anything, back up the destination database and stop the
AshReplicant pipeline on **every node**. The database lock makes the schema
transition atomic, but it cannot prove an idle old node has been stopped.

Update the dependency to 1.0.0 and add Igniter as a development dependency if
the host does not already have it. Current code accepts 0.4.0's `apply_ledger`
option only as a compile-time upgrade marker and refuses to activate a sink
that still carries it. The selected Repo's configured Ash domains must register
the compiled checkpoint resource. The task uses AshPostgres to generate that
resource's current snapshot in a disposable directory before applying its plan.

Run a redacted dry-run first. Repeat `--binding` once for every configured sink;
each JSON object names the sink, the generated pipeline module, and the source
identity the operator has independently verified:

```bash
mix ash_replicant.upgrade 0.4.0 1.0.0 \
  --repo MyApp.Repo \
  --destination-database destination_db \
  --binding '{"sink":"MyApp.ReplicantSink","pipeline":"MyApp.Replicant.Pipeline","source_system_id":"...","source_database":"..."}' \
  --dry-run
```

The task reads the selected destination before writing host source. It verifies the
exact legacy or current table shape and ties every populated row to exactly
one binding. It permits dormant configured sinks with no row and reports
only structural state and counts.

It halts without source changes for missing, shared, ambiguous, foreign, or
partially upgraded checkpoints; unreadable or dynamic legacy supervision; a
non-default effective dynamic Repo; an unsupported version range; or a missing
or foreign resource snapshot. Slot names, identities, watermarks, connection
options, and source diffs are never printed.

Apply the same plan, inspect and commit the generated host migration, current
resource snapshot, pipeline module, supervision change, runtime configuration,
and removed `apply_ledger` marker, then run the migration while the all-node stop
assertion remains true:

```bash
mix ash_replicant.upgrade 0.4.0 1.0.0 \
  --repo MyApp.Repo \
  --destination-database destination_db \
  --binding '{"sink":"MyApp.ReplicantSink","pipeline":"MyApp.Replicant.Pipeline","source_system_id":"...","source_database":"..."}' \
  --yes

ASH_REPLICANT_PIPELINES_STOPPED=1 mix ecto.migrate
```

The required migration invocation is
`ASH_REPLICANT_PIPELINES_STOPPED=1 mix ecto.migrate`; the generated migration
refuses without that explicit assertion.

The migration takes a destination-scoped advisory transaction lock and an
`ACCESS EXCLUSIVE` checkpoint-table lock, records a checksummed private rollback
ledger, binds each legacy row to its declared identity, and converts the schema
in one transaction. An exact already-current database and matching generated
source are idempotent no-ops. After migration, deploy/start the 1.0.0 host and
verify the pipeline binds the expected source before accepting it as healthy.

### Rollback boundary

Stop every pipeline node again and roll the generated database migration back
**before** restoring the 0.4.0 host artifact or dependency:

```bash
ASH_REPLICANT_PIPELINES_STOPPED=1 mix ecto.rollback --step 1
```

Rollback succeeds only when the checkpoint rows still match the migration's
checksummed ledger and no 1.0-only timeline, contract, snapshot, origin, new-row,
removed-row, or advanced-watermark state exists. Timestamp-only migration
metadata does not block it. A missing, malformed, or tampered ledger also
refuses.

If 1.0 has written durable state, restore from backup or remain on 1.0;
discarding that state to force a downgrade is unsupported. After a successful
database rollback, restore the exact pre-upgrade host source/artifact and only
then restart the old pipeline.

## Add snapshot provenance

The two attributes are ordinary `bytea` columns, so generate migrations the
normal way after adding them:

```bash
mix ash_postgres.generate_migrations --name add_snapshot_provenance
```

Both are nullable by design: existing rows carry `NULL` until an attempt first
stamps them, and a `NULL` fingerprint simply means "no provenance recorded
yet". Nothing backfills them. A row carrying a `NULL` marker is treated as
unseen. A completed attempt retires that row within the managed scope.

The generated checkpoint resource also changed: the reserved-but-inert
`snapshot_generation` column is replaced by `snapshot_state`. Nothing ever wrote
it, so `mix ash.codegen` produces a drop of an always-NULL column and an add of
another; migrate normally, no data capture required.

**If you rely on the old first-chunk clear.** If an older deployment relies on the first-chunk clear, migrate it before
retrying a snapshot. The current snapshot path keeps rows the source has
dropped until a provenance-backed attempt retires them. Declare
`snapshot_provenance true` with the two attributes and the private mark/retire
actions to get retirement back, on the fenced completion path described above.

## Prepare a message-routed sink for recovery horizons

Run `mix ash.codegen` and migrate the checkpoint to add the nullable
`digest_key_state` column. Configure `:ash_replicant, :horizon_provenance_keys`
before starting the sink. If your AshOnetime store predates its logical
partitions, run `mix ash_onetime.gen.logical_partitions` in your host app.
See [recovery horizons](../topics/operations/recovery-horizons.md).

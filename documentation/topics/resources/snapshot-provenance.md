<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Snapshot provenance and retirement

Declare how snapshot retries recognize unchanged rows and how a completed
backfill retires rows absent from the source.

A snapshot retry must not repeat a host business effect for a row that did not
change. Converging to the same final state is not enough: a create, destroy, or
SCD2 close can carry an append-only local effect even when a later upsert
converges. So a snapshot-managed resource stores a keyed fingerprint of the
values its host action was given, plus a marker for the attempt that last saw
the row ([ADR-0017](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0017-snapshot-provenance-and-restart.md)).

## Snapshot retry guarantees

V1 retry and incremental resume are physically effect-once for resources declaring
`snapshot_provenance true`. A keyed fingerprint suppresses repeated host actions.
V1 binds one checkpoint-owned attempt per delivery run. Incremental
`snapshot_progress/0` arms a durable attempt before the reader and stream start.
Each chunk commits its exact progress, row effects, membership, and ordinal cursor
together.

Stream changes carry the attempt marker. A completion-token hash
prevents re-scanning after completion.

Snapshot callbacks preserve existing rows. Resources that opt into provenance
retire missing rows at completion. Other resources keep rows the source
drops. See [migration steps](../../how-to/upgrade.md#add-snapshot-provenance).

## Opting a resource in

```elixir
replicant do
  source_table "orders"
  snapshot_provenance true
end

attributes do
  # ... your mirrored columns ...
  attribute :replica_fingerprint, :binary, public?: false, writable?: false
  attribute :replica_seen_attempt, :binary, public?: false, writable?: false
end

actions do
  defaults [:read, :destroy, create: :*, update: :*]

  update :replicant_mark_seen do
    public? false
    accept []
    require_atomic? false
    change AshReplicant.Snapshot.MarkSeen
  end

  destroy :replicant_retire_unseen do
    public? false
  end
end
```

`snapshot_provenance` defaults to `false`, so a resource that does not back a
snapshot needs no change at all.

Under `history_strategy :scd2` the retirement action is an `:update` (it closes
the open version) and leaves closed history intact:

```elixir
update :replicant_retire_unseen do
  public? false
  accept [:valid_to_lsn]
end
```

Both action names are configurable via `snapshot_mark_action` and
`snapshot_retire_action`.

Under **`strategy :context` multitenancy** (non-global) you must also declare a
retained-scope enumerator. Completion retires per tenant scope and never
tenant-blind; attribute multitenancy enumerates itself from its discriminator
column, but context multitenancy has none, so your application is the only
authority on which scopes exist, including tenants entirely absent from the source snapshot.

```elixir
replicant do
  # ...
  snapshot_provenance true
  snapshot_tenant_scope_action :replicant_retained_scopes
end

actions do
  action :replicant_retained_scopes, {:array, :string} do
    public? false
    run MyApp.RetainedTenants
  end
end
```

It is a private generic action returning `{:array, _}`. Because it is custom
code the adapter cannot inspect, its `run` module declares
`AshReplicant.DestinationParticipant` like any other. A missing, raising, or
malformed enumeration, including one carrying a blank scope, which Ash would
treat as NO tenant. fails completion closed with
`:snapshot_scope_incomplete`.

## What the compile-time verifier enforces

`AshReplicant.Resource.Verifiers.ValidateSnapshotProvenance` fails the build
(a Spark diagnostic, build-blocking under `--warnings-as-errors`) unless:

- both protected attributes exist, are binary-storage, `public?: false`,
  `writable?: false`, and are not classified sensitive (they carry no row
  value. never list them in `sensitive`);
- **no action accepts either one**, and no action declares an argument named
  for either one. Both are input paths, and either would let a host forge
  membership so a changed row looks "already seen";
- the mark action exists, is a private (`public? false`) `:update`, and is the
  **only** owner of `change AshReplicant.Snapshot.MarkSeen`; the verifier rejects
  that change on every other action and in the global `changes` block, because
  either path could stamp ordinary host business updates;
- the retirement action exists, is private, and is a `:destroy` under `:scd1`
  or an `:update` under `:scd2`.

On a multitenant resource, both actions are treated as sink-selected actions by
`ValidateActionMultitenancy`, so neither may declare `multitenancy :bypass` or
`:bypass_all`.

`AshReplicant.Snapshot.MarkSeen` is the only write path to the two attributes.
It reads them from the sink-supplied changeset context and writes through
`Ash.Changeset.force_change_attribute/3`; an absent or malformed context fails
the changeset closed rather than silently marking nothing.

## Provenance keys

The fingerprint is an HMAC-SHA-256 under host-managed keys, tagged with both
the canonical encoding version and the key version:

```elixir
config :ash_replicant,
  snapshot_provenance_keys: [{1, System.fetch_env!("ASH_REPLICANT_PROVENANCE_KEY_V1")}]
```

Same shape as `:message_digest_keys`: a non-empty list of
`{positive_integer_version, binary_key}` with unique versions and keys of at
least 16 bytes. The highest version is ACTIVE; lower versions are RETAINED.

**Rotate by adding, never by replacing.** Keep an old version as long as any
row or incomplete attempt still names it. Dropping a key that rows still name
fails closed. Comparison returns an error rather than reporting every row as
changed, because reporting "changed" would re-run every host business action.

If any mapped resource declares `snapshot_provenance true`, activation
preflights this configuration and refuses to start without it.

## How a V1 retry behaves

The checkpoint row carries one versioned, HMAC-authenticated `snapshot_state`
envelope: the attempt id, the delivery run that owns it, the admitted contract
digest, and the completion replay fence. Everything below happens under that
row's `FOR UPDATE` lock, so chunks, completion and retirement serialize against
each other across nodes.

1. **Binding.** Each `AshReplicant.PipelineOwner` activation mints a random
   256-bit delivery run. The first actual `handle_snapshot/2` callback of a run
   binds it to a fresh random attempt; later callbacks reuse it. An
   operator-authorized re-export under a LATER owner rotates the attempt even
   when PostgreSQL hands back the same consistent point. `first_for_table?`
   plays no part in attempt identity, and authorizes no deletion.
2. **Per row.** Resolve the tenant and the current open target, recompute the
   fingerprint, and on a match invoke ONLY the private mark action. A changed or
   new row runs the normal host business action and is then stamped. Marking is
   an internal effect and is reported as one; it is not a host business effect.
3. **Completion.** Check the replay fence first. A completion already recorded
   for this delivery run and LSN returns BEFORE any row scan, so a redelivered
   completion cannot retire a stream write that landed after the original.
   Otherwise enumerate every destination tenant scope, retire the managed open
   rows whose marker differs through your retire action with `tenant:` set,
   advance the watermark, and commit `complete` state, one transaction.

An attempt is bound to the admitted contract (sink config, destination
manifest, code identity, source contract). Resuming under drift fails closed
with `:snapshot_state_invalid`; so does a tampered or undecodable envelope.
Under SCD2, retirement CLOSES the unseen open version and never touches closed
history.

## How incremental resume behaves

Configure Replicant's sink-owned mode only after every mapped resource has the
row contract above:

```elixir
AshReplicant.start_link(
  # sink, connection, publication, source_identity ...
  go_forward_only: false,
  snapshot: [mode: :incremental, chunk_rows: 1_000, max_pending_chunks: 4]
)
```

1. **Prepare.** Replicant calls `snapshot_progress/0` before it can start the
   reader or stream. Under the checkpoint lock, absent state mints an `armed`
   attempt and returns `:backfill_pending`; an armed/active attempt with no first
   chunk token returns the same marker after restart. Otherwise resume authenticates
   and returns the exact token already committed. A complete token returns without
   reactivating membership or re-checking the current admitted contract. Impossible
   progress/state pairings, incomplete-attempt drift, tamper, or a missing retained
   key fail closed.
2. **Chunk.** Each `handle_snapshot/2` chunk reads the active attempt, applies
   fingerprint-gated rows, advances the durable operation-key ordinal cursor,
   and stores the exact opaque `context.progress` plus its authenticated hash in
   the same destination transaction. A fault commits none of those effects.
3. **Concurrent stream.** Every streamed insert/update committed while the
   attempt is armed or active runs the normal host action, then stamps its new
   fingerprint and the same membership marker before the stream watermark
   advances. Deletes remove or close normally. The Replicant collision
   window makes the later stream image win.
4. **Complete.** Replicant sends one empty `handle_snapshot/2` callback with
   `backfill_complete?: true`. Completion retires unseen open rows, stores the
   exact complete token and matching progress/completion hashes, and does not alter
   the stream watermark. Redelivery of that token returns before any scan,
   including after a later stream write or admitted-contract deployment.

Replicant bounds keyed and keyless contention at three discarded table
attempts, distinguishes reconnect from contention, and applies pending-chunk
backpressure. AshReplicant checks those behaviors with black-box tests.

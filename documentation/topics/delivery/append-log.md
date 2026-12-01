<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Append-log delivery

Configure a sink that stores immutable change events. Select its initial-state
intent and understand where delivery completeness begins.

Choose `sink_kind: :append_log` on the sink and declare `initial_state:` as
`:go_forward` or `:snapshot`. It must agree with `snapshot:` at startup.
Activation refuses a mixed resource set with `:sink_kind_mixed` and mismatched
initial state with `:initial_state_mismatch`. Go-forward delivery uses
`handle_slot_origin/2` to check the origin.

## Declare the append target

Create the event resource and generate its migration in the host application.

```elixir
defmodule MyApp.Events.OrderEvent do
  use Ash.Resource,
    domain: MyApp.Events,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshReplicant.Resource]

  postgres do
    table "order_events"
    repo MyApp.Repo
  end

  replicant do
    source_table "orders"
    append_log true
    # `:halt` (default) or `:append` — record the structural truncate event.
    on_truncate :append
  end

  attributes do
    uuid_primary_key :event_id

    # The five append-identity axes, plus the two structural labels and the
    # backfill attempt. Names are configurable (`append_commit_lsn_attribute`
    # and friends); these are the defaults.
    attribute :source_system_id, :string, allow_nil?: false, public?: true
    attribute :source_database, :string, allow_nil?: false, public?: true
    attribute :slot_name, :string, allow_nil?: false, public?: true
    attribute :commit_lsn, :integer, allow_nil?: false, public?: true
    attribute :ordinal, :integer, allow_nil?: false, public?: true
    attribute :operation, :string, allow_nil?: false, public?: true
    attribute :origin, :string, allow_nil?: false, public?: true
    attribute :snapshot_attempt, :binary, public?: true

    # The mapped payload — ordinary source columns, under the same skip,
    # sensitive and tenant rules a state mirror uses.
    attribute :id, :string, public?: true
    attribute :note, :string, public?: true
    # Destination-only logical-message payload. Content is binary-storage.
    attribute :message_prefix, :string, public?: true
    attribute :message_content, :binary, public?: true
  end

  identities do
    identity :append_identity, [
      :source_system_id, :source_database, :slot_name, :commit_lsn, :ordinal
    ]
  end

  actions do
    defaults [:read]

    # The IMMUTABLE create action — the only delivery path. Update, upsert and
    # destroy actions never are. Manual actions and arbitrary action/global
    # create changes are rejected because they can rewrite the identity after
    # input validation.
    create :append do
      accept [
        :source_system_id, :source_database, :slot_name, :commit_lsn, :ordinal,
        :operation, :origin, :snapshot_attempt, :id, :note,
        :message_prefix, :message_content
      ]
    end
  end
end
```

Back the five-column identity with a unique index. Generate the index with
`mix ash.codegen` from the identity declaration. Keep structural attributes
non-null except for the stream-optional `snapshot_attempt`.

## What the compile-time verifier enforces

`ValidateAppendLog` rejects, at build time:

- a missing structural attribute, one whose storage is wrong for its role, one
  marked `sensitive?: true`, one listed in `sensitive`, or a structural attribute
  other than `snapshot_attempt` that is nullable;
- a missing append action, an append action that is not a `:create`, one that
  declares its OWN upsert (that would replace the sink's conflict target and let
  a duplicate delivery mutate a stored event), or one that fails to accept a
  structural attribute; manual actions and arbitrary action or global create
  changes are rejected because they can replace the insert or rewrite an identity
  axis after validation (AshCloak encryption of non-structural payload is the sole
  admitted change);
- an append identity that is missing, or whose keys are not EXACTLY the five
  axes, a narrower key makes two distinct same-transaction effects collide, a
  wider one lets a replay append twice;
- an attribute-multitenant target whose append identity omits `all_tenants?
  true` (Ash would otherwise prepend the tenant discriminator to the conflict
  target, so it no longer matches the five-column unique index);
- `history_strategy :scd2`, `snapshot_provenance true`, or `on_truncate
  :mirror` / `:close` on an append target. These options update or delete immutable records.
- `on_truncate :append` beside a declared tenant source (a TRUNCATE is
  tenant-blind and carries no row to resolve a tenant from), and `on_truncate
  :append` on a state-mirror resource.

One obligation is NOT compile-checkable: a source column sharing a name with a
structural attribute. The verifier does not know the live source columns, so
that collision halts value-free at delivery (`:config_invalid`) before any
append.

## Operation shapes

| change | `operation` | `origin` | payload |
|---|---|---|---|
| insert | `"insert"` | `"stream"` | the new record |
| update | `"update"` | `"stream"` | the new record |
| delete | `"delete"` | `"stream"` | the admitted OLD record |
| truncate | `"truncate"` | `"stream"` | structural event only |
| message | `"message"` | `"stream"` | routed prefix and binary content |
| snapshot | `"snapshot"` | `"snapshot"` | the row, plus the attempt id |

A delete appends the complete old record, so **every append source table requires
`REPLICA IDENTITY FULL`**, tenant-scoped or not. DEFAULT identity carries only
primary-key columns and would silently append an incomplete delete event.

For an append sink, each `message_routes` entry must target the configured
append action on a non-tenant append resource. The action must accept the
configured message prefix and content attributes; content must use binary storage.

Transactional messages use the transaction commit LSN and their shared ordinal;
standalone messages use their WAL LSN and ordinal zero. These two attributes are
destination-only and coverage never expects them on the source table.

`append_message_prefix_attribute` and `append_message_content_attribute`
default to `:message_prefix` and `:message_content`.
State-mirror message routes retain ADR-0015's AshOnetime profile unchanged.

## Append-once, and what it rests on

Delivery runs `upsert?: true` against `append_identity` with an EMPTY
`upsert_fields`, which AshPostgres renders as a no-op conflict clause. A
lawfully re-delivered WAL position appends ONCE and the stored payload is never
overwritten. The append and checkpoint commit in one locked destination transaction.

## The origin floor

A `:go_forward` append sink writes the slot origin it first started from to the
checkpoint's `origin_floor`, once, on its first admitted activation. **No
completeness claim covers data before that floor.** Later reconnect origins are
moving resume facts, never replacement floors:

- a slot CREATED this session arriving at a log that already claims a floor
  halts `:append_origin_gap`. The previous slot is gone, so PostgreSQL no
  longer retains the WAL between the log's frontier and the new consistent
  point;
- an appended event above the durable checkpoint halts
  `:append_frontier_divergent`. The divergence indicates a torn write.

Replicant does not filtered-WAL idle-advance an `:append_log` sink. The gap check
therefore compares a reused origin directly to the durable watermark: any higher
origin was advanced by another consumer or operator and halts `:append_origin_gap`
before streaming. On a quiet append publication in a busy cluster, publish a
normal heartbeat transaction to advance the checkpoint and release retained WAL.

## Boundaries

- An append sink cannot run INCREMENTAL snapshots: that mode requires
  `snapshot_provenance true` on every mapped resource, which an append target
  may not declare (`:snapshot_unsupported`).
- A non-global `strategy :context` append target is refused on a go-forward sink
  (`:append_frontier_unavailable`). A global context target reads its tenantless
  frontier through the Repo search path.
- A `:snapshot`-intent append sink needs `:ash_replicant,
  :snapshot_provenance_keys` configured, the backfill attempt id lives in the
  checkpoint's authenticated state envelope. Activation fails closed without it.
- Separate mirror and append pipelines may use separate slots and checkpoints.
  One slot is not claimed to serve both sink kinds.

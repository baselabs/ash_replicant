<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# 6. Destination transaction boundary

Date: 2026-08-14

## Status

Accepted for the 1.0.0 release line. The final Consequences bullet ("The
checkpoint row is still keyed by the existing schema until B2 binds the
admitted source identity and canonical manifest durably") is discharged by
[ADR-0007](0007-source-bound-checkpoint-effect-once.md); this ADR's
transaction-boundary mechanism is unchanged and now terminates on that row.

## Context

AshReplicant acknowledges WAL only after the destination work succeeds. A mapped
row, a host action reached from that row, an auxiliary action, an AshOnetime claim,
or the checkpoint can still escape rollback if it uses another Repo or opens an
independent transaction. A primary-key upsert can hide that escape because replay
converges to the same final row while the physical effect happened twice.

Ash can describe framework-owned changes, validations, preparations,
relationships, and manual actions, but it cannot prove the body of arbitrary
Elixir code. AshPostgres also permits a dynamic Repo identity, so comparing only
the configured Repo module is insufficient. AshOnetime's nonce strategy rejects
reuse and is therefore incompatible with normal WAL replay; a commit LSN alone is
also not unique when one transaction contains several effects.

## Decision

- Sink compilation and activation build one deterministic destination manifest.
  Its roots are the checkpoint action and every mapped resource's selected read,
  create, destroy, and SCD2 close actions. Reflection recursively follows
  framework-managed relationships and every declared custom participant. Cycles,
  missing actions, opaque callbacks, and a mismatch between discovered resources
  and an action's `touches_resources` declaration fail admission.
- Every resource in that closure must use `AshPostgres.DataLayer`, declare the
  sink's literal Repo, and resolve to that Repo's admitted effective dynamic Repo.
  The raw and effective Repo checks reject callable, foreign, non-Postgres, and
  split read/write targets before delivery. The admitted dynamic Repo is pinned in
  the process and passed through Ash data-layer context for every action.
- `AshReplicant.DestinationParticipant` is the only public declaration mechanism
  for arbitrary custom code. A provider returns `:no_database` or literal Ash
  resource/action references. A declaration cannot authorize raw SQL, a different
  Repo, asynchronous work, or an external effect. This is a trust boundary: the
  manifest verifies the declaration and its closure, but cannot prove that an
  arbitrary function body told the truth.
- The node-local per-slot destination lease has shared operation holds and
  exclusive lifecycle holds. Every admitted callback (including reads and the
  census) holds a shared lease through its database work and terminal recording;
  shared holders run concurrently. Activation, stop, offline operators and owner
  cleanup take an exclusive lease. A queued exclusive request bars later shared
  requests until existing holders drain; release and monitored holder death wake
  waiters directly. Replicant serializes delivery, and checkpoint row locks retain
  transaction ordering, including the census's digest-key witness update. One
  immutable admitted generation holds the sink config, manifest, code/config
  fingerprints, source-session expectation, publication, dynamic Repo identity,
  and generation reference. A mutating callback holds the lease through database
  commit or rollback and rechecks the generation around each participant and the
  checkpoint. Supported replacement is stop, then start and re-admit; in-place
  code/config drift fails closed.
- Generated Replicant callbacks invoke the admitted `Sink.Impl` operations
  directly and are final. There is no host-overridable effect hook that can
  acknowledge delivery without the mapped actions and checkpoint.
- Mapped writes continue through host Ash actions with `authorize?: false` and
  their nested transaction disabled so they join the sink's ambient transaction.
  Host validations, changes, AshCloak hooks, and tenancy run; host policies are not
  re-gated. Existing sink-owned truncate SQL remains its narrow, quoted,
  in-transaction trust boundary and is not extensible through participant metadata.
- The permanent checkpoint remains the WAL replay/resume authority. A local
  auxiliary action may additionally use AshOnetime only when admission proves
  `:idempotency` with `:with_action`, fail-closed PostgreSQL storage in the same
  destination Repo, no external effect, a private non-null `operation_key`, the
  exact versioned participant scope and supported response handling. The replay
  identity is exactly source system identifier, source database, slot name,
  commit LSN, ordinal, and participant. `operation_key/2` derives the key supplied
  to the protected action. Nonce, independent-commit, external, opaque-store, and
  incomplete identity profiles are rejected.

  **Amendment (roadmap B6 / U3, 2026-08-14).** The minted operation identity
  gains a SEVENTH, sink-minted component — the per-invocation label
  (`:close_prior | :close_current | :open | :destroy_prior | :upsert`) —
  appended to the canonical encoding by `operation_key/2`. The DECLARED
  replay identity above stays exactly six-axis: the label is not
  host-controllable (a declared discriminator axis would be a forgeable
  replay identity — see
  [ADR-0010](0010-host-action-contract.md) for the derivation and the
  collision it closes). This decision's walk is also extended by ADR-0010:
  a notifier whose `load/2` returns a non-empty statement must declare
  destination participation for the `:notifier` kind (the dependency
  pre-load read runs inside the admitted transaction; suppression covers
  dispatch only).
- Action and preparation `SetContext` declarations may not replace `:data_layer`;
  admission rejects table/schema/Repo redirection. The dynamic (MFA) context form
  cannot be inspected statically, so it is admissible ONLY when the module behind
  the MFA declares its effects through `AshReplicant.DestinationParticipant`. AshOnetime must use
  `AshOnetime.Cache.None`; a behavior-conforming external cache is still an
  out-of-transaction effect and is rejected.
- Static AshOnetime relations are checked at activation. Context-tenant relations
  are checked inside the destination transaction under the resolved tenant before
  the protected action. Claims, auxiliary effects, stored responses, mapped rows,
  and checkpoint therefore commit or roll back together.
- Append-only effect observers, callback sequencing, and fault switches are
  compiled from test configuration only. No
  production `apply_ledger` API or table participates in the guarantee.
- The exported delivery callbacks cover streaming transactions, Replicant v1
  and incremental snapshots, logical messages, and sink-owned transaction
  batches. Each later capability composed its participants with this boundary;
  append-log delivery remains absent until roadmap C4.

## Consequences

- Cross-Repo and non-Postgres action graphs fail before a destination effect or
  checkpoint write. A fault after an admitted effect rolls the whole destination
  transaction back, including AshOnetime state.
- Distinct same-transaction effects do not collide because ordinal and participant
  are part of the replay identity. Normal replay returns the stored idempotent
  result instead of rejecting a reused nonce.
- The guarantee covers declared and framework-discoverable database effects. A
  dishonest arbitrary provider remains outside what Elixir reflection can prove;
  hosts must not conceal raw SQL, external calls, asynchronous work, or foreign
  Repo use behind a declaration.
- V1 and incremental snapshot effects, provenance, progress, retirement, and the
  source-bound checkpoint share this admitted transaction boundary. ADR-0017's
  permanent completion fences and durable attempt state prevent restart from
  repeating already committed host business effects.
- The checkpoint row is still keyed by the existing schema until B2 binds the
  admitted source identity and canonical manifest durably. B5, B6, and C1 through
  C4 retain their classified-data, host-action, message, batch, snapshot, and
  append-specific obligations.

## Evidence

- `AshReplicant.Destination` builds the recursive manifest, validates Repo and
  participant closure, admits the WAL-safe AshOnetime profile, and preflights its
  PostgreSQL relations.
- `AshReplicant.run_callback/4` pins the admitted generation and holds the per-slot
  lease; `AshReplicant.Sink.Impl` owns the outer transaction and checkpoint.
- Destination, effect-once, SCD2, and snapshot tests use append-only observers plus
  cross-Repo and rollback mutations to distinguish logical convergence from
  physical effect-once behavior.

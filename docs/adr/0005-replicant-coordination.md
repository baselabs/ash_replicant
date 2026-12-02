<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# 5. Replicant 1.x coordination

Date: 2026-08-13

## Status

Accepted for the 1.0.0 release line. The final Decision bullet's deferral
("Persisting the accepted source identity and resolver/publication manifest
with checkpoint state remains B2 work") is discharged by
[ADR-0007](0007-source-bound-checkpoint-effect-once.md), which owns the
durable binding; the activation comparison decided here remains binding's
step 1.

## Context

AshReplicant previously admitted Replicant 0.3.x, which did not expose the
actual replication-session identity required to reject source drift before
checkpoint lookup. Replicant 1.0.0 added that frozen callback and the secure
Postgrex 0.22.4 floor. Replicant 1.1.0 then fixed valid float-array casting,
post-halt incremental-window rejection, and snapshot-reader connection-option
precedence. Replicant 1.2.0 added the typed slot-origin callback, fail-closed
unknown-checkpoint/absent-slot handling, and typed telemetry values; 1.2.1 bounds
keyed incremental-snapshot contention; 1.2.2 adds an explicit pre-first-chunk
pending state and safe live-slot origin recovery after a crash; 1.2.3 retains
append WAL until durable delivery or an explicit published heartbeat. A sibling checkout is not release evidence;
the consumer must prove the fetched Hex package and its callback ordering.

At the time of the original decision, the adapter supported only Replicant's v1
snapshot. Logical messages, sink-owned transaction batches, and incremental
snapshot progress remained disabled until their destination atomicity,
idempotency, and provenance contracts landed.

## Decision

- The original public dependency was `>= 1.2.3 and < 2.0.0-0`. CI resolved exact
  1.2.3 as the compatibility floor and the selector-free lock as separate
  mandatory cells. *(Amended 2026-09-29: the floor and lock moved to
  1.3.0 — Replicant 1.3.0's `lsn_from_string/1` contract change and casting
  fixes; see ADR-0002's 2026-09-29 amendment.)*
- Production activation requires an operator-pinned PostgreSQL system identifier
  and database. The generated sink compares those values plus the configured slot
  and normalized publication against `Replicant.SessionIdentity` from the actual
  replication connection before checkpoint lookup. It returns only a fixed
  structural mismatch error.
- Activation is serialized per slot. The resolver, identity, publication, and a
  unique generation reference are installed together. Failed-start cleanup may
  erase only its own generation; a duplicate cannot replace the active one.
- The adapter forwards Replicant's `streaming`, `max_inflight_lag`,
  `max_command_retries`, and `failover` options unchanged. It preserves v1
  `snapshot: true`; enables incremental mode only when every mapped resource has
  snapshot provenance; and exposes sink-owned batch and logical-message
  callbacks only through their destination-side atomicity and AshOnetime
  contracts. Append-log delivery is governed by ADR-0018.
- Release order is dependency first: Replicant 1.x is published and fetched before
  AshReplicant can publish a release requiring it. Tags are immutable. If a defect
  is found, publish a compatible Replicant patch and update the AshReplicant lock;
  retire an unsafe Hex release when warranted rather than moving a tag. If no safe
  compatible patch exists, AshReplicant publication remains blocked.
- Durable source identity and resolver/publication binding is owned by
  [ADR-0007](0007-source-bound-checkpoint-effect-once.md). The activation
  comparison here remains the first admission step before that checkpoint-bound
  contract is read or advanced.

## Consequences

- A production start without explicit source identity fails before the pipeline
  or resolver generation is active.
- Both the oldest admitted Replicant release and the current release are tested;
  a green current lock cannot substitute for the floor proof.
- Replicant 1.2.2's slot-origin, typed-telemetry, checkpoint/slot, bounded
  contention, and pending-backfill recovery fixes are mandatory release foundations. AshReplicant enables a
  Replicant mode only after its own destination-side contract lands. Replicant
  1.2.3's append-WAL retention is additionally mandatory for append sinks.
- Rolling back AshReplicant code does not require moving Replicant tags. The safe
  floor for the original Replicant 1.x rollout was 1.2.3. Earlier 1.x packages
  reintroduce data-integrity or value-safety defects.
- ADR-0007 carries the durable checkpoint binding required for source-bound
  effect-once semantics; this ADR continues to own the replication-session
  comparison that precedes it.

## Amendment (2026-08-20)

The original callback deferral is discharged by
[ADR-0015](0015-logical-message-effects.md),
[ADR-0016](0016-atomic-batch-delivery.md), and
[ADR-0017](0017-snapshot-provenance-and-restart.md). Those records own the live
message, batch, and incremental-snapshot contracts respectively. Append-log
delivery subsequently landed under [ADR-0018](0018-append-log-delivery.md),
raising the package-wide Replicant floor to 1.2.3 because the transport must not
idle-advance filtered append WAL.

## Amendment (2026-11-29)

Replicant 2.1.0 introduced the shared `supported_server_version?/1` check for
source admission and diagnosis ([ADR-0027](0027-postgresql-server-support.md)).
It also moved the Postgrex requirement to `~> 0.23`.

## Amendment (2026-12-02)

The public dependency is `>= 4.0.0 and < 5.0.0-0`. Replicant validates
start options against closed key lists. The adapter forwards `receive_timeout`
for intake recovery and `origin` for WAL origin selection, and normalizes
`go_forward_only` to a boolean using the adapter's existing start semantics.

The source release probe refuses pgoutput local-only filtering before the
session identity callback can bind a checkpoint. The contract includes the
effective policy. The decoder default stays implicit so existing fingerprints,
including those used by snapshot attempts, keep their meaning. See
[pipeline admission](../../documentation/topics/operations/pipeline-admission.md)
for transport options and events.

## Evidence

- The original qualification used Replicant 1.2.3 and Postgrex 0.22.4 from Hex.
- The compatibility matrix verifies the exact floor and selector-free lock
  independently. See the [current locks](../../documentation/topics/about/compatibility.md).
- The release-contract checker verifies the Hex lock, public dependency shape,
  `SessionIdentity`, callback, and connection-order source from the fetched package.
- Live PostgreSQL integration tests prove identity-before-checkpoint and v1
  snapshot convergence, interruption, operator reset, retry, and stream resume.

<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# AshReplicant architecture

Understand where AshReplicant fits in an AshPostgres CDC pipeline and
which guarantees the host actions and checkpoint provide.

AshReplicant implements `Replicant.Sink` for state mirrors, validity-windowed
history, and immutable append logs.

| Layer | Responsibility |
|---|---|
| PostgreSQL | Logical decoding output |
| Replicant | Slots, protocol, decoding, transaction assembly, WAL ordering, snapshot extraction and acknowledgment |
| AshReplicant | Source mapping, tenant routing, sensitive attribute verification, Ash actions and the destination checkpoint |
| Ash | Multitenancy declarations, policy, validation and action execution |

The sink runs host actions with `authorize?: false`. Validations, changes,
AshCloak hooks, and multitenancy still execute. The host owns its resources and
actions. Replicant handles transport and stays tenant-blind. Physical failover
and cross-database topology are operator concerns.

See [effect-once delivery](../delivery/effect-once.md), the
[destination boundary](../delivery/destination-boundary.md), and
[source-bound checkpoints](../delivery/checkpoints.md).

<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Rules for working with AshReplicant

Use these rules when configuring a host resource, sink, or pipeline. See the
[compatibility table](documentation/topics/about/compatibility.md) for supported
runtimes, database releases, and dependencies.

## Install and admit a pipeline

Use `mix igniter.install ash_replicant` in an existing AshPostgres app. Supply
the actual source identity and select its table set before starting the generated
supervisor. Use one of the two decoder/table-set pairs.

```elixir
# Correct: select a pglogical replication set.
[decoder: :pglogical, replication_sets: ["orders"]]

# Incorrect: publication is the pgoutput option.
[decoder: :pglogical, publication: "orders"]
```

Size `max_inflight_lag` for queued and retained replication payload. Monitor retained
WAL separately. Set `receive_timeout` to enable recovery from receive silence.

Set `origin: :none` for local-only WAL delivery or `origin: :any` for all origins.
Check [decoder defaults and source support](documentation/topics/operations/pipeline-admission.md#replication-origin-filtering).
Follow the [origin mode cutover](documentation/how-to/upgrade.md#change-the-replication-origin-mode)
before changing the effective policy of a bound pipeline.

Run preflight before activation. Read doctor output in the running application
when you need node-local readiness. See [installation](documentation/how-to/install.md),
[pipeline admission](documentation/topics/operations/pipeline-admission.md), and
[diagnosis](documentation/how-to/diagnose.md).

## Route effects through Ash

Declare primary create and destroy actions on the host resource. The sink
invokes the host actions with `authorize?: false`; changes, validations,
tenancy, and encryption hooks run. Keep auxiliary effects inside the admitted
AshPostgres Repo and declare custom action participants. Use local transactional
idempotency for WAL retries.

```elixir
# Correct: declare the resource's primary actions.
actions do
  defaults [:read, :destroy, create: [:id, :amount]]
end

# Incorrect in a sink-selected action: write directly to another Repo.
OtherRepo.insert!(receipt)
```

See the [destination transaction boundary](documentation/topics/delivery/destination-boundary.md)
for action declarations, idempotency keys, and notifier loads.

## Scope tenants and protect sensitive data

Declare Ash multitenancy and supply a deterministic tenant source. Require
`REPLICA IDENTITY FULL` on tenant-scoped source tables so old rows carry their
tenant. Map each sensitive column to an AshCloak-encrypted or binary attribute,
or skip it.

```elixir
# Correct: resolve a plaintext tenant discriminator and skip a sensitive column.
replicant do
  tenant_attribute :org_id
  sensitive [:raw_reference]
  skip [:raw_reference]
end

# Incorrect on the action used for delivery: bypass tenant scoping.
multitenancy :bypass
```

Keep row values, message bytes, and tenant values out of errors, logs, and
telemetry. Follow the [tenant and data protection guide](documentation/topics/resources/tenancy-and-sensitive-data.md)
for the corresponding Repo configuration.

## Keep checkpoints bound and choose one delivery mode

Use the generated checkpoint resource and keep it private. Choose either a
state mirror or an append log for each sink. Read the
[append-log contract](documentation/topics/delivery/append-log.md) before
choosing an origin, and opt into
[snapshot provenance](documentation/topics/resources/snapshot-provenance.md)
when retries must retire missing rows without repeating unchanged effects.

Follow the [recovery matrix](documentation/how-to/recover.md) for halts and the
[upgrade guide](documentation/how-to/upgrade.md) for legacy checkpoints.

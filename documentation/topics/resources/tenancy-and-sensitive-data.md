<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Tenant routing and sensitive data

Configure tenant extraction and sensitive columns on resources that consume
rows from a shared source.

## Declare the tenant source

`tenant_attribute` resolves a plaintext source column per row. `tenant_mfa`
takes `{Module, :function, [extra_args]}` and calls the function with the source
record followed by those arguments. Resolve the tenant from both the new and
old row shapes. The sink passes it to Ash as `tenant:`.

```elixir
replicant do
  source_table "orders"
  tenant_attribute :org_id
  sensitive [:encrypted_reference]
  skip [:internal_field]
end

multitenancy do
  strategy :attribute
  attribute :org_id
end
```

A tenant source requires an Ash `multitenancy` block. For the `:attribute`
strategy, declare a plaintext, non-sensitive, non-binary discriminator.
Non-global multitenant resources need a tenant source. Sink-selected actions
cannot declare `multitenancy :bypass` or `:bypass_all`.

## Tenant reassignment

On a tenant-scoped mirror, every update and delete resolves BOTH the old and
new tenant before any write.

An absent, blank, `false`, or raising old-side
resolution halts (`:tenant_required` / `:tenant_resolution_failed`,
`shape: "side=old"`). An update whose `old_record` is missing entirely (the
DEFAULT-identity shape) halts too. Same-tenant updates apply normally;
reassignment relocates the row (SCD1) or terminally closes the old-tenant
version and opens the new one (SCD2). This is safe to require precisely
because the preflight enforces FULL identity, so `old_record` carries the
tenant on every update and delete (an unchanged TOASTed discriminator still
halts. Use a tenant column that remains present in the old record).

## Sensitive columns

Map every `sensitive` column to an AshCloak-encrypted attribute, a binary-storage
attribute, or a column listed in `skip`. If you choose binary storage, the host
is responsible for encryption. AshCloak hooks run on upsert. The verifier checks
target types at compile time. Keep the tenant discriminator out of `sensitive`.

## Keep diagnostics free of row values

For host AshPostgres actions, configure the admitted Repo's Ecto
`default_options/1` to include `log: false, telemetry_event: nil`. AshPostgres
passes these defaults to its Repo reads and writes. Configure `log: false` on
the Repo for direct SQL clients such as AshOnetime, and keep raw query events
from that Repo out of telemetry collectors. They can carry query parameters and
results. See [telemetry and recovery horizons](../operations/recovery-horizons.md).

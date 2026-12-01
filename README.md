<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

[![CI](https://github.com/baselabs/ash_replicant/actions/workflows/ci.yml/badge.svg)](https://github.com/baselabs/ash_replicant/actions/workflows/ci.yml)
[![Hex version](https://img.shields.io/hexpm/v/ash_replicant.svg)](https://hex.pm/packages/ash_replicant)
[![HexDocs](https://img.shields.io/badge/docs-HexDocs-purple)](https://hexdocs.pm/ash_replicant)
[![REUSE](https://api.reuse.software/badge/github.com/baselabs/ash_replicant)](https://api.reuse.software/info/github.com/baselabs/ash_replicant)
[![MIT](https://img.shields.io/hexpm/l/ash_replicant.svg)](LICENSE)

# AshReplicant

AshReplicant adapts [Replicant](https://hexdocs.pm/replicant/) to deliver
committed PostgreSQL changes into your AshPostgres resources. Use it to keep a
state mirror, record validity-windowed history, or retain an immutable change log.

- Commits host actions and the source-bound checkpoint in the same destination transaction.
- Resolves each row's tenant and stops delivery when it cannot resolve a required tenant.
- Checks that sensitive columns map to encrypted or binary attributes, or are skipped.
- Checks source coverage and the admitted contract while the pipeline runs.

## Install

Run from an AshPostgres application with Igniter.

```sh
mix igniter.install ash_replicant
```

## Mirror a table

Add a resource to a domain listed by the generated sink. This resource maps a
source table called `orders` to a destination table called `mirrored_orders`.
The source publication includes `orders` with a UUID primary key and a numeric
`amount`.

```elixir
defmodule MyApp.Shop.Order do
  use Ash.Resource,
    domain: MyApp.Shop,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshReplicant.Resource]

  postgres do
    table "mirrored_orders"
    repo MyApp.Repo
  end

  replicant do
    source_table "orders"
  end

  attributes do
    attribute :id, :uuid, primary_key?: true, public?: true
    attribute :amount, :decimal, public?: true
  end

  actions do
    defaults [:read, :destroy, create: [:id, :amount]]
  end
end
```

Follow [Start a state mirror](documentation/tutorials/get-started.md) to
configure the source, run preflight, apply the destination migrations, and start
delivery.

## Tutorials

- [Start a state mirror](documentation/tutorials/get-started.md)
- [Interactive tour](documentation/tutorials/ash-replicant-tour.livemd)

## Topics

- [Architecture](documentation/topics/about/architecture.md)
- [Effect-once delivery](documentation/topics/delivery/effect-once.md)
- [Tenant routing and sensitive data](documentation/topics/resources/tenancy-and-sensitive-data.md)
- [Pipeline admission and census](documentation/topics/operations/pipeline-admission.md)

## How-to

- [Install AshReplicant](documentation/how-to/install.md)
- [Diagnose a pipeline](documentation/how-to/diagnose.md)
- [Recover a pipeline](documentation/how-to/recover.md)
- [Upgrade AshReplicant](documentation/how-to/upgrade.md)

## Reference

- [AshReplicant.Resource DSL](documentation/dsls/DSL-AshReplicant.Resource.md)
- [Elixir API](https://hexdocs.pm/ash_replicant/AshReplicant.html)
- [Usage rules](usage-rules.md)

See [compatibility](documentation/topics/about/compatibility.md) for supported runtimes, databases, and dependencies.

## License

[MIT](LICENSE).

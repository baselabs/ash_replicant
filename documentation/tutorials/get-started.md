<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Start a state mirror

Use this tutorial to mirror a PostgreSQL table into an existing AshPostgres
application. It walks through the generated modules and the source admission
checks to run before enabling the pipeline.

[Install AshReplicant](../how-to/install.md) before configuring the pipeline.

## Configure the source

After installation, configure the source with the connection and identity
you verify on that server.

1. **Configure the pipeline.** Until this exists, `MyApp.Replicant.Pipeline`
   supervises nothing (see `AshReplicant.Pipeline`):

   ```elixir
   config :my_app, MyApp.Replicant.Pipeline,
     connection: [hostname: "standby.example.com", database: "source_db"],
     publication: "shop_orders_pub",
     source_identity: [system_identifier: "7378697629483820647", database: "source_db"],
     go_forward_only: true
   ```

   A configuration that is present but missing `:connection`, `:source_identity`, or the
   selected decoder’s table set raises at startup.
2. **Mark the resources you mirror** with the `AshReplicant.Resource` extension and
   list their domains in the sink's `domains` (see step 3 below). Every
   published table must be mapped or explicitly ignored, or the pipeline refuses to
   start.
3. **Set `ALTER TABLE <table> REPLICA IDENTITY FULL`** on the SOURCE database for
   every tenant-scoped, SCD2-with-non-PK-business-key, or append-log source table.
4. **Add the optional key material** only if you use the features that need it:
   `:message_digest_keys` for logical-message routing and
   `:snapshot_provenance_keys` for snapshot provenance.

## Wire the Ash resources

### 1. Define the checkpoint resource

```elixir
defmodule MyApp.Replicant.Checkpoint do
  use AshReplicant.Checkpoint,
    repo: MyApp.Repo,
    domain: MyApp.Replicant
end
```

The macro creates an AshPostgres resource backed by
`ash_replicant_checkpoints`. See [source-bound checkpoints](../topics/delivery/checkpoints.md)
for its key and the session binding.

The generated resource uses `Ash.Policy.Authorizer` with no policies, so
external access is denied by default. To grant specific access, declare
a host policy.

```elixir
defmodule MyApp.Replicant.Checkpoint do
  use AshReplicant.Checkpoint,
    repo: MyApp.Repo,
    domain: MyApp.Replicant

  policies do
    default_access_type :strict

    policy always() do
      authorize_if MyApp.Checks.SystemActor
    end
  end
end
```

The sink reads and upserts the checkpoint with `authorize?: false`, so it bypasses
policy. effect-once is unaffected whatever you declare, including nothing (the
default). Hosts that already front the resource with their own authorization can
reproduce the earlier unguarded shape with `authorizers: []`
([ADR-0014](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0014-internal-trust-and-lifecycle-ownership.md)).

For existing slot-only checkpoints, follow the [upgrade guide](../how-to/upgrade.md).

### 2. Register the mirror domain with the sink

```elixir
defmodule MyApp.Replicant.Sink do
  use AshReplicant.Sink,
    repo: MyApp.Repo,
    domains: [MyApp.Shop],
    checkpoint_resource: MyApp.Replicant.Checkpoint,
    slot_name: "my_app_replicant"
end
```

Declare the slot name on the sink. It also identifies the active resolver generation.

See [logical-message routing](../topics/delivery/logical-messages.md) for optional message routes.

### 3. Mark source resources with the extension

Add the [example resource on the home page](../../README.md#mirror-a-table)
to the sink's `MyApp.Shop` domain and generate its destination migration.
Follow the [tenancy guide](../topics/resources/tenancy-and-sensitive-data.md)
for a tenant-scoped mapping.

The extension uses the host's primary create action for upsert and its primary
destroy action for deletes. See the [DSL reference](../dsls/DSL-AshReplicant.Resource.md)
for source overrides, upsert identities, and truncate and schema-change policies.

### 4. Start the pipeline

From the host application, after setting its source configuration, run:

```sh
mix ash_replicant.preflight --pipeline MyApp.Replicant.Pipeline
```

A passing report ends with `status=pass exit_code=0`. Review any skipped
checks, then review and apply the destination migration before starting delivery.
See the [diagnosis guide](../how-to/diagnose.md#exit-codes) for all exit codes.

Start the generated supervisor with your application. For direct supervision,
use the following options with `AshReplicant.start_link/1` or pass them to
`AshReplicant.PipelineOwner` as a child of your supervisor.

```elixir
AshReplicant.start_link(
  sink: MyApp.Replicant.Sink,
  connection: [hostname: "standby.example.com", database: "source_db"],
  publication: "shop_orders_pub",
  source_identity: [system_identifier: "7378697629483820647", database: "source_db"],
  go_forward_only: true,
  snapshot: false,
  census: [interval_ms: 60_000, jitter_ratio: 0.1, timeout_ms: 10_000],
  max_inflight_lag: 64 * 1024 * 1024,
  receive_timeout: 60_000,
  max_command_retries: 5,
  failover: false
)
```

The `slot_name` comes from the sink. It keys the
active resolver generation and the replication slot name. Start/stop activation is
serialized per slot so a duplicate cannot overwrite or erase the winner's generation.

For direct supervision, use a temporary `AshReplicant.PipelineOwner` child.
The child spec uses `shutdown: :infinity` to let admitted database work drain
and the terminal record settle before shutdown. Use the same start options
as above. The owner clears the resolved generation when delivery ends.

This example budgets 64 MiB for queued replication payload and enables the receive
watchdog. See [pipeline admission](../topics/operations/pipeline-admission.md) for
transport, snapshot, and census options.

<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Install AshReplicant

Add AshReplicant to an AshPostgres application using Igniter or write the same
host modules by hand.

## Install with Igniter

The [Igniter command on the home page](../../README.md#install) adds the dependency and
runs `mix ash_replicant.install`, which generates the
domain, checkpoint, sink, and pipeline supervisor; registers the domain; supervises
the pipeline; imports AshReplicant's formatter metadata; and queues
`mix ash.codegen install_ash_replicant` for the checkpoint migration. In an app
that already has `ash_replicant` as a dependency, run the installer directly:

```bash
mix ash_replicant.install --repo MyApp.Repo --slot shop_orders
```

`--repo` selects among several discovered AshPostgres repos; when none exists,
generate one with `mix ash_postgres.install` first. `--slot` defaults to
`<otp_app>_replicant`. `--domain`, `--checkpoint`, `--sink`, and `--pipeline`
rename individual artifacts.

The installer writes no connection, table set, source identity, or keys.
The generated pipeline supervises *nothing* until you configure it.
Re-running the installer on the same project is a no-op.

The installer refuses ambiguous or invalid declarations. A malformed name,
missing or ambiguous Repo, conflicting target module, unreadable binding, or
changed checkpoint, sink, or pipeline identity stops the plan before it
writes files. The message names the setting to fix. Re-keying a live sink to
another slot requires a deliberate checkpoint and replay decision.

Igniter is optional. Without it, the installer prints how to add it. You can
also wire the same host modules manually.

### Manual installation

Define the installer's four host modules. Add the package to your app's Mix
dependencies before compiling.

<!-- ash-replicant-manual-install-modules:start -->
```elixir
# lib/my_app/replicant.ex
defmodule MyApp.Replicant do
  use Ash.Domain,
    otp_app: :my_app

  resources do
    resource MyApp.Replicant.Checkpoint
  end
end

# lib/my_app/replicant/checkpoint.ex
defmodule MyApp.Replicant.Checkpoint do
  use AshReplicant.Checkpoint,
    repo: MyApp.Repo,
    domain: MyApp.Replicant
end

# lib/my_app/replicant/sink.ex
defmodule MyApp.Replicant.Sink do
  use AshReplicant.Sink,
    repo: MyApp.Repo,
    domains: [],
    checkpoint_resource: MyApp.Replicant.Checkpoint,
    slot_name: "my_app_replicant"
end

# lib/my_app/replicant/pipeline.ex
defmodule MyApp.Replicant.Pipeline do
  use AshReplicant.Pipeline,
    otp_app: :my_app,
    sink: MyApp.Replicant.Sink
end
```
<!-- ash-replicant-manual-install-modules:end -->

Then add `:ash_replicant` to the formatter's existing `import_deps`, preserving
every existing formatter entry; register and supervise the generated modules;
and generate the checkpoint migration:

```elixir
# .formatter.exs — merge into the existing list; keep every other key
[
  import_deps: [:ash, :ash_postgres, :ash_replicant],
  inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"]
]
```

```elixir
# config/config.exs — register the domain and pin Ash's string-length
# counting basis to codepoints (the basis ash_replicant's contracts and
# generated migrations are authored against; Ash >= 3.33 warns until the
# basis is explicit)
config :ash, default_string_length_count: :codepoints
config :my_app, ash_domains: [MyApp.Replicant]
```

Set the Ash string-length counting basis to `:codepoints` in the host app
for both install paths. AshReplicant leaves global Ash configuration under
the host's control.

```elixir
# lib/my_app/application.ex — supervise the pipeline
children = [
  MyApp.Repo,
  MyApp.Replicant.Pipeline
]
```

```bash
mix ash.codegen install_ash_replicant
mix ecto.migrate
```

Generate the checkpoint migration from your resource snapshots.
Then [configure the source and map its tables](../tutorials/get-started.md).

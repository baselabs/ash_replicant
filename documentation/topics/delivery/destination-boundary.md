<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Destination transaction boundary

Use this guide when mirrored actions invoke custom Ash code, local auxiliary
actions, or notifier loads.

## Destination transaction boundary

Every admitted destination resource uses the sink's literal AshPostgres Repo and
the same effective dynamic Repo. Admission recursively walks checkpoint, mapped,
relationship, cascade, SCD2, and declared auxiliary actions. It fails before
delivery on a foreign/dynamic Repo, non-Postgres resource, missing action, recursive
participant cycle, or mismatch between the discovered closure and the containing
action's `touches_resources`.

Generated callbacks call the admitted sink implementation directly and cannot be
overridden through an internal effect hook. Admission rejects `SetContext` values
that replace `:data_layer` (a dynamic/MFA context is admissible only when its
module declares `DestinationParticipant`), and AshOnetime-protected participants
must use `AshOnetime.Cache.None` so cache work cannot escape rollback.

Admission verifies the declaration. The host remains responsible for every
effect in the callback body.
Never conceal raw SQL, another Repo, asynchronous work, or an external effect
behind one. The containing action's `touches_resources` must exactly equal the
resources reached through all providers.

Custom changes, validations, preparations, manual actions, callbacks, types, and
tenant resolvers implement `AshReplicant.DestinationParticipant` and return either
`:no_database` or literal resource/action references:

<!-- ash-replicant-destination-participant-example:start -->
```elixir
defmodule MyApp.ReplicantReceiptParticipant do
  @behaviour AshReplicant.DestinationParticipant

  alias AshReplicant.DestinationParticipant.{ActionRef, Context, ReplayIdentity}

  @impl AshReplicant.DestinationParticipant
  def destination_participants(_opts, %Context{}) do
    {:ok,
     {:actions,
      [
        %ActionRef{
          resource: MyApp.MirrorReceipt,
          action: :record,
          replay_identity: %ReplayIdentity{
            participant: :mirror_receipt,
            components: [
              :source_system_identifier,
              :source_database,
              :slot_name,
              :commit_lsn,
              :ordinal,
              :participant
            ]
          }
        }
      ]}}
  end
end
```
<!-- ash-replicant-destination-participant-example:end -->

### Replay protection for auxiliary actions

The claim, response, auxiliary effect, mapped rows, and checkpoint share one
transaction. An auxiliary action can use AshOnetime local idempotency in
the admitted Repo. Fail closed on store errors. Accept a private non-null
string `operation_key` under the exact versioned participant scope and derive
it with `AshReplicant.DestinationParticipant.operation_key/2`.

The supplied context carries an `invocation:` label. When deriving a key for
replay, use the same label as the original effect: `:close_prior`,
`:close_current`, `:open`, `:destroy_prior`, `:upsert`, `:message`,
`:mark_seen`, `:retire_unseen`, or `:append`. Admission rejects AshOnetime one-time
nonces, independent commits, external effects, opaque stores, and incomplete
replay identities for WAL replay.

### Notifiers with a dependency pre-load

The sink suppresses notification dispatch for mirrored changes. Ash can still
run a notifier's dependency load within the delivery transaction. The
statement can change between admission and delivery, so a notifier with a
load must declare its action references and route the load through
`AshReplicant.Notifier`.

Declare `AshReplicant.DestinationParticipant` and replace the notifier's
`load/2` with `preload/2`. Put `use Ash.Notifier` before
`use AshReplicant.Notifier` so the latter controls `load/2`.

<!-- ash-replicant-notifier-wrapper-example:start -->
```elixir
defmodule MyApp.UsageRulesOrderNotifier do
  use Ash.Notifier
  use AshReplicant.Notifier

  @behaviour AshReplicant.DestinationParticipant

  alias AshReplicant.DestinationParticipant.{ActionRef, Context}

  @impl Ash.Notifier
  def notify(_notification), do: :ok

  @impl AshReplicant.Notifier
  def preload(_resource, _action), do: [:total]

  @impl AshReplicant.DestinationParticipant
  def destination_participants(_opts, %Context{resource: resource, action: action})
      when action != :read do
    {:ok, {:actions, [%ActionRef{resource: resource, action: :read}]}}
  end

  def destination_participants(_opts, _context), do: {:ok, :no_database}
end
```
<!-- ash-replicant-notifier-wrapper-example:end -->

During delivery, the wrapper checks the statement and action references
against the admitted generation before Ash uses them. It remains an ordinary
notifier for host writes. Admission probes the wrapper twice and rejects any
overridden `load/2` that skips it.

Admission names the resource, action, and notifier when a declaration is
missing (`:destination_notifier_required`), bypasses the wrapper
(`:destination_notifier_unwrapped`), or varies between probes
(`:destination_notifier_unstable`). Delivery may return
`{:invalid_destination_config, reason}` with `:notifier_load_drift`,
`:notifier_load_unadmitted`, or `:notifier_load_probe_failed`.

A notifier that never loads dependencies needs no load declaration.

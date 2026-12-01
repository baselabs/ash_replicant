# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.Resource.Verifiers.ValidateActionMultitenancy do
  @moduledoc """
  Compile-verifier (surfaced as a Spark diagnostic; build-blocking under
  `--warnings-as-errors`): the **sink-selected actions** of a multitenant replicant
  resource must not declare `multitenancy :bypass` / `:bypass_all`.

  The sink mirrors through the host's PRIMARY create (upsert, and the SCD2 version-open),
  PRIMARY destroy, and — for an SCD2 resource — the configured `history_close_action`.
  It also READS through the PRIMARY read: the SCD2 close (`Ash.bulk_update`) and mirror
  delete (`Ash.bulk_destroy`) build an `Ash.Query.do_filter` over the primary read to
  match the rows they update/delete, and under the stream strategy that read must be
  tenant-scoped. Ash keys the tenant scoping on each action's `:multitenancy` mode:

  - `:enforce` (default) — force-sets/filters the discriminator AND requires a tenant → scoped;
  - `:allow_global` — force-sets/filters when a tenant is present (the sink ALWAYS passes a
    resolved tenant, fail-closed on nil/`false`) → scoped;
  - `:bypass` / `:bypass_all` — neither scopes nor requires → the tenant the sink passes is
    **silently ignored** and the write/read spans tenants (fail-open isolation). On a read this
    lets a `bulk_update`/`bulk_destroy` match and mutate ANOTHER tenant's rows.

  So this verifier rejects `:bypass` / `:bypass_all` on any sink-selected action (primary
  read/create/destroy, the SCD2 close, and — when `snapshot_provenance true` — the private
  snapshot mark and retire actions) of a multitenant resource. It fires only when the resource
  declares multitenancy (a non-multitenant resource has no tenant to bypass). A non-sink action's
  mode is the host's business and is not checked. Messages are value-free — they name the action
  and its declared mode, never a row value.
  """
  use Spark.Dsl.Verifier

  alias Ash.Resource.Info, as: AshInfo
  alias AshReplicant.Resource.Verifiers
  alias Spark.Dsl.Verifier
  alias Spark.Error.DslError

  @bypass_modes [:bypass, :bypass_all]

  @impl true
  def verify(dsl_state) do
    if multitenant?(dsl_state) do
      case Enum.find(sink_actions(dsl_state), &bypasses?/1) do
        nil -> :ok
        action -> {:error, bypass_error(action, dsl_state)}
      end
    else
      :ok
    end
  end

  defp multitenant?(dsl_state), do: not is_nil(AshInfo.multitenancy_strategy(dsl_state))

  # The actions the sink drives: the primary READ (the `bulk_update`/`bulk_destroy` row match),
  # primary create (upsert + SCD2 version-open), primary destroy, and (SCD2 only) the configured
  # close action. `primary_action/2` and `action/2` accept a compile-time `dsl_state`; missing
  # actions are dropped.
  defp sink_actions(dsl_state) do
    [
      AshInfo.primary_action(dsl_state, :read),
      AshInfo.primary_action(dsl_state, :create),
      AshInfo.primary_action(dsl_state, :destroy)
    ]
    |> maybe_add_close_action(dsl_state)
    |> maybe_add_provenance_actions(dsl_state)
    |> Enum.reject(&is_nil/1)
  end

  defp maybe_add_close_action(actions, dsl_state) do
    if Verifier.get_option(dsl_state, [:replicant], :history_strategy) == :scd2 do
      close = Verifier.get_option(dsl_state, [:replicant], :history_close_action)
      [close && AshInfo.action(dsl_state, close) | actions]
    else
      actions
    end
  end

  # S01 (ADR-0017): the private mark and retire actions are sink-driven writes
  # like any other. A bypassing retire action would delete or close ANOTHER
  # tenant's identically-keyed rows during completion — the same fail-open
  # isolation this verifier already rejects on the mirror path, so it belongs
  # in the same set rather than in a second check.
  defp maybe_add_provenance_actions(actions, dsl_state) do
    if Verifier.get_option(dsl_state, [:replicant], :snapshot_provenance) == true do
      [:snapshot_mark_action, :snapshot_retire_action]
      |> Enum.map(&Verifier.get_option(dsl_state, [:replicant], &1))
      |> Enum.map(fn name -> name && AshInfo.action(dsl_state, name) end)
      |> Enum.concat(actions)
    else
      actions
    end
  end

  defp bypasses?(action), do: action.multitenancy in @bypass_modes

  defp bypass_error(action, dsl_state) do
    DslError.exception(
      module: Verifier.get_persisted(dsl_state, :module),
      path: [:actions, action.name],
      location: Verifiers.location(dsl_state, [:actions, action.name]),
      message:
        "the sink-selected action #{inspect(action.name)} declares " <>
          "`multitenancy #{inspect(action.multitenancy)}`, which makes Ash IGNORE the per-row " <>
          "tenant the sink passes — the mirror write (or a `bulk_update`/`bulk_destroy` row match) " <>
          "would span tenants UNSCOPED (fail-open isolation). Use `:enforce` (the default) or " <>
          "`:allow_global` on the sink-selected actions of a multitenant resource, so it fails " <>
          "closed here."
    )
  end
end

# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.Apply.Scd2 do
  @moduledoc """
  SCD2 (validity-windowed) apply strategy, dispatched from `Apply.apply_change/3` when
  `Info.history_scd2?(resource)`. Each change CLOSES the current open version (an Ash
  `bulk_update` through the host close action, tenant-scoped, so it never retires
  another tenant's identically-keyed version) and OPENS a new version (host `:create`
  upsert by the `(business_key, valid_from_lsn)` identity), inside the sink's outer
  transaction (`transaction: false`). Op-dependent close predicate: the re-opened record's
  close uses `valid_from_lsn < lsn` (don't clobber the version being re-opened at `lsn`); a
  TERMINAL close — a delete, or the retired OLD key of a pk-changing update — uses
  `valid_from_lsn <= lsn` (retire a version opened in the same commit too). Value-free: every
  raising op is scrubbed to a structural reason.
  """

  alias AshPostgres.DataLayer.Info, as: PGInfo
  alias AshReplicant.Apply.Context
  alias AshReplicant.{Error, Resolver, Sql}
  alias AshReplicant.Resource.Info
  alias Ecto.Adapters.SQL

  @spec apply(map(), module(), Replicant.Change.t(), DateTime.t() | nil) :: :ok
  def apply(config, resource, %{op: op} = change, ts) when op in [:insert, :update] do
    # The B4 tri-modal prelude (symmetric with Apply): resolve BOTH tenants up
    # front; :indeterminate halts BEFORE any write. The old-tenant open
    # version retires on a business-key change OR a :reassigned transition.
    {:ok, transition, prelude_old_tenant, prelude_new_tenant} =
      Resolver.require_tenant_pair!(resource, change, op)

    if op == :update and (bk_changed?(resource, change) or transition == :reassigned) do
      # The old (business key, tenant) pairing is being RETIRED — either the business key
      # changed, OR the row was reassigned to a new tenant (same business key, new tenant).
      # In BOTH cases the OLD-tenant open version must be terminally closed: without this a
      # tenant reassignment would leave the old-tenant version OPEN forever while a fresh
      # open version is created under the new tenant, so the entity reads as "current" under
      # BOTH tenants (a silent double-current split — the SCD2 analogue of the SCD1 relocate).
      # The close runs under the OLD tenant (resolved from old_record) and is TERMINAL — the
      # inclusive `<= lsn` predicate the delete path uses. A same-commit_lsn insert-then-change
      # opens the old version at exactly `lsn`; the open-path `< lsn` would miss it and leave a
      # ghost. Inclusive is safe for the normal cross-txn case (old version opened at lsn < this).
      close_current(config, resource, change.old_record, change, ts, prelude_old_tenant,
        inclusive?: true,
        invocation: :close_prior
      )
    end

    tenant =
      if op == :update,
        do: prelude_new_tenant,
        else: Resolver.resolve_tenant!(resource, change.record, :upsert)

    close_current(config, resource, change.record, change, ts, tenant,
      inclusive?: false,
      invocation: :close_current
    )

    open_version(config, resource, change, ts, tenant)
    :ok
  rescue
    e -> reraise Error.scrub(e, resource, :upsert), __STACKTRACE__
  catch
    # D3: throw/exit scrub with the same op label (the sink boundary above
    # converts the reraised scrub to the halted error).
    :throw, value -> reraise Error.scrub_caught(value, resource, :upsert), __STACKTRACE__
    :exit, value -> reraise Error.scrub_caught(value, resource, :upsert), __STACKTRACE__
  end

  def apply(config, resource, %{op: :delete} = change, ts) do
    tenant = Resolver.resolve_tenant!(resource, change.old_record, :destroy)

    close_current(config, resource, change.old_record, change, ts, tenant,
      inclusive?: true,
      invocation: :close_prior
    )

    :ok
  rescue
    e -> reraise Error.scrub(e, resource, :destroy), __STACKTRACE__
  catch
    :throw, value -> reraise Error.scrub_caught(value, resource, :destroy), __STACKTRACE__
    :exit, value -> reraise Error.scrub_caught(value, resource, :destroy), __STACKTRACE__
  end

  def apply(config, resource, %{op: :truncate} = change, ts) do
    case Info.replicant_on_truncate!(resource) do
      :close ->
        close_all(config, resource, change.commit_lsn, ts)

      :mirror ->
        mirror_wipe(config, resource)

      :halt ->
        raise Error.exception(
                reason: :truncate_halt,
                resource: resource,
                op: :truncate,
                shape: "#{change.schema}.#{change.table}"
              )
    end
  rescue
    e -> reraise Error.scrub(e, resource, :truncate), __STACKTRACE__
  catch
    :throw, value -> reraise Error.scrub_caught(value, resource, :truncate), __STACKTRACE__
    :exit, value -> reraise Error.scrub_caught(value, resource, :truncate), __STACKTRACE__
  end

  # Tenant-blind close of window columns only. Real column names via attribute.source || name;
  # only declared columns set. Mirrors the :mirror raw DELETE trust boundary (operator-trust
  # quoted idents, VALUES parameterized, no row values).
  defp close_all(config, resource, lsn, ts) do
    schema = PGInfo.schema(resource) || "public"
    table = PGInfo.table(resource)
    to_lsn = column(resource, Info.replicant_history_valid_to_lsn_attribute!(resource))

    {sets, params} =
      [{to_lsn, lsn}]
      |> maybe_set(
        resource,
        opt(Info.replicant_history_valid_to_timestamp_attribute(resource)),
        ts
      )
      |> maybe_set(resource, opt(Info.replicant_history_current_attribute(resource)), false)
      |> build_set()

    SQL.query!(
      config.repo,
      "UPDATE " <>
        Sql.quote_identifier(schema) <>
        "." <>
        Sql.quote_identifier(table) <>
        " SET " <>
        sets <>
        " WHERE " <> Sql.quote_identifier(to_lsn) <> " IS NULL",
      params
    )

    :ok
  end

  defp mirror_wipe(config, resource) do
    schema = PGInfo.schema(resource) || "public"
    table = PGInfo.table(resource)

    SQL.query!(
      config.repo,
      "DELETE FROM " <> Sql.quote_identifier(schema) <> "." <> Sql.quote_identifier(table),
      []
    )

    :ok
  end

  defp column(resource, attr) do
    to_string(Ash.Resource.Info.attribute(resource, attr).source || attr)
  end

  defp maybe_set(list, _resource, nil, _value), do: list
  defp maybe_set(list, resource, attr, value), do: [{column(resource, attr), value} | list]

  defp build_set(pairs) do
    {frags, params, _i} =
      Enum.reduce(pairs, {[], [], 1}, fn {col, val}, {frags, params, i} ->
        {[Sql.quote_identifier(col) <> " = $#{i}" | frags], [val | params], i + 1}
      end)

    {frags |> Enum.reverse() |> Enum.join(", "), Enum.reverse(params)}
  end

  defp close_current(config, resource, record, change, ts, tenant, opts) do
    invocation = Keyword.fetch!(opts, :invocation)
    lsn = change.commit_lsn
    action = Info.replicant_history_close_action!(resource)
    Context.preflight_onetime!(config, tenant, resource, action, :upsert)
    Context.verify_notifier_loads!(config, resource, action, :upsert)
    # Fail closed on a nil business key BEFORE building the close query: a nil value
    # would produce `bk IS NULL and ...`, match 0 rows, and SILENTLY close nothing —
    # losing the no-silent-lost-delete contract on the terminal (delete) path (unlike
    # the open path, which fails at `allow_nil? false`). Mirrors `Apply.destroy_by_pk`'s
    # PK-nil guard. Value-free structural reason; the per-clause `rescue` scrubs it.
    if resource
       |> Resolver.business_key_values(record)
       |> Enum.any?(fn {_k, v} -> is_nil(v) end) do
      raise Error.exception(reason: :sink_failed, resource: resource, op: :sink)
    end

    query =
      resource
      |> Resolver.open_version_query(record, lsn, opts)
      |> Ash.Query.set_context(Context.action_context(config, change, invocation))

    Ash.bulk_update!(
      query,
      action,
      close_input(resource, lsn, ts),
      strategy: [:atomic, :stream],
      transaction: false,
      tenant: tenant,
      authorize?: config.authorize?,
      context: Context.action_context(config, change, invocation),
      return_notifications?: true,
      return_errors?: true
    )

    :ok
  end

  defp open_version(config, resource, change, ts, tenant) do
    record = change.record
    lsn = change.commit_lsn
    action = Resolver.upsert_action(resource)
    Context.preflight_onetime!(config, tenant, resource, action, :upsert)
    Context.verify_notifier_loads!(config, resource, action, :upsert)
    {inputs, upsert_fields} = Resolver.version_open_input(resource, record, %{lsn: lsn, ts: ts})

    Ash.create!(resource, inputs,
      action: action,
      upsert?: true,
      upsert_identity: Resolver.upsert_identity(resource),
      upsert_fields: upsert_fields,
      tenant: tenant,
      authorize?: config.authorize?,
      context: Context.action_context(config, change, :open),
      transaction?: false,
      return_notifications?: true
    )

    :ok
  end

  @doc """
  The window-column input that CLOSES a version at `lsn` (and `ts`, when the
  resource declares the optional timestamp columns). Shared with completion-time
  retirement (`AshReplicant.Snapshot.Retirement`), so an unseen version closes
  through exactly the same columns as a streamed close.
  """
  @spec close_input(module(), integer(), DateTime.t() | nil) :: map()
  def close_input(resource, lsn, ts) do
    to_lsn = Info.replicant_history_valid_to_lsn_attribute!(resource)
    to_ts = opt(Info.replicant_history_valid_to_timestamp_attribute(resource))
    current = opt(Info.replicant_history_current_attribute(resource))

    %{to_lsn => lsn}
    |> maybe_put(to_ts, ts)
    |> maybe_put(current, false)
  end

  defp bk_changed?(resource, %{record: r, old_record: o}) when is_map(o),
    do: Resolver.business_key_values(resource, r) != Resolver.business_key_values(resource, o)

  defp bk_changed?(_resource, _change), do: false

  defp opt({:ok, v}), do: v
  defp opt(_), do: nil
  defp maybe_put(map, nil, _v), do: map
  defp maybe_put(map, k, v), do: Map.put(map, k, v)
end

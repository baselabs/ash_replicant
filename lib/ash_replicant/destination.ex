# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.Destination do
  @moduledoc false

  alias AshReplicant.Destination.NotifierLoads
  alias AshReplicant.DestinationParticipant
  alias AshReplicant.DestinationParticipant.{ActionRef, Context, ReplayIdentity}
  alias AshReplicant.Resource.Info
  alias AshReplicant.Sql
  alias Ecto.Adapters.SQL
  alias Spark.Dsl.Extension, as: DslExtension

  @core_code_modules [
    AshReplicant,
    AshReplicant.Append,
    AshReplicant.Apply,
    AshReplicant.Apply.Context,
    AshReplicant.Apply.Scd2,
    AshReplicant.Destination,
    AshReplicant.Destination.NotifierLoads,
    AshReplicant.DestinationParticipant,
    AshReplicant.Error,
    AshReplicant.Lease,
    AshReplicant.Messages,
    AshReplicant.PipelineGuard,
    AshReplicant.Resolver,
    AshReplicant.Resource.Info,
    AshReplicant.Sink,
    AshReplicant.Sink.Impl,
    AshReplicant.Sql,
    AshReplicant.Telemetry
  ]

  defmodule Entry do
    @moduledoc false
    @enforce_keys [
      :role,
      :resource,
      :action,
      :source,
      :tenant_mode,
      :replay_identity,
      :protection
    ]
    defstruct [:role, :resource, :action, :source, :tenant_mode, :replay_identity, :protection]

    @type t :: %__MODULE__{
            role: atom(),
            resource: module(),
            action: atom(),
            source: module() | {:notifier, module()} | :framework,
            tenant_mode: :inherit,
            replay_identity: ReplayIdentity.t() | nil,
            protection: map() | nil
          }
  end

  defmodule Manifest do
    @moduledoc false
    @enforce_keys [:repo, :entries, :onetime_prefixes_by_action, :notifier_loads, :digest]
    defstruct [:repo, :entries, :onetime_prefixes_by_action, :notifier_loads, :digest]

    @type prefix :: nil | String.t() | {:context_tenant, module()}
    @type action_key :: {module(), atom()}
    @type t :: %__MODULE__{
            repo: module(),
            entries: [Entry.t()],
            onetime_prefixes_by_action: %{optional(action_key()) => [prefix()]},
            # Every admitted action's notifier `load/2` fingerprints — the
            # binding delivery re-checks before it runs the action, and (via
            # the digest) the generation revalidation re-checks at every
            # callback entry.
            notifier_loads: %{
              optional(action_key()) => %{
                optional(module()) => AshReplicant.Destination.NotifierLoads.binding()
              }
            },
            digest: binary()
          }
  end

  defmodule Generation do
    @moduledoc false
    @enforce_keys [
      :reference,
      :sink,
      :sink_config,
      :sink_config_digest,
      :resolver_index,
      :manifest,
      :manifest_digest,
      :source_contract,
      :source_connection,
      :coverage,
      :code_modules,
      :code_fingerprint,
      :source_identity,
      :source_set,
      :dynamic_repo,
      :delivery_run,
      :first_bind,
      :owner
    ]
    defstruct @enforce_keys

    @type t :: %__MODULE__{
            reference: reference(),
            sink: module(),
            sink_config: map(),
            sink_config_digest: binary(),
            resolver_index: map(),
            manifest: Manifest.t(),
            manifest_digest: binary(),
            source_contract: AshReplicant.Checkpoint.Identity.contract(),
            source_connection: keyword() | nil,
            coverage: term(),
            code_modules: [module()],
            code_fingerprint: binary(),
            source_identity: map(),
            source_set: AshReplicant.SourceSet.t(),
            dynamic_repo: atom() | pid(),
            delivery_run: binary(),
            first_bind: :atomics.atomics_ref(),
            owner: pid()
          }
  end

  @safe_changes [
    AshCloak.Changes.Encrypt,
    # Package-owned (S02 / ADR-0017): force-changes the two protected provenance
    # attributes from the sink-supplied changeset context and reaches no
    # database. The compile verifier already proves it can sit on exactly one
    # private action per resource.
    AshReplicant.Snapshot.MarkSeen,
    Ash.Resource.Change.Atomic,
    Ash.Resource.Change.AtomicSet,
    Ash.Resource.Change.Filter,
    Ash.Resource.Change.GetAndLock,
    Ash.Resource.Change.GetAndLockForUpdate,
    Ash.Resource.Change.Increment,
    Ash.Resource.Change.OptimisticLock,
    Ash.Resource.Change.PreventChange,
    Ash.Resource.Change.Select,
    Ash.Resource.Change.SetAttribute,
    Ash.Resource.Change.SetContext
  ]

  @safe_validations [
    Ash.Resource.Validation.ActionIs,
    Ash.Resource.Validation.All,
    Ash.Resource.Validation.Any,
    Ash.Resource.Validation.ArgumentDoesNotEqual,
    Ash.Resource.Validation.ArgumentEquals,
    Ash.Resource.Validation.ArgumentIn,
    Ash.Resource.Validation.AttributeDoesNotEqual,
    Ash.Resource.Validation.AttributeEquals,
    Ash.Resource.Validation.AttributeIn,
    Ash.Resource.Validation.AttributesPresent,
    Ash.Resource.Validation.ByteSize,
    Ash.Resource.Validation.Changing,
    Ash.Resource.Validation.Compare,
    Ash.Resource.Validation.Confirm,
    Ash.Resource.Validation.DataOneOf,
    Ash.Resource.Validation.Match,
    Ash.Resource.Validation.Negate,
    Ash.Resource.Validation.OneOf,
    Ash.Resource.Validation.Present,
    Ash.Resource.Validation.StringLength
  ]

  @safe_preparations [
    Ash.Resource.Preparation.SetContext
  ]

  @unsafe_function_modules [
    Ash.Resource.Change.AfterAction,
    Ash.Resource.Change.AfterTransaction,
    Ash.Resource.Change.BeforeAction,
    Ash.Resource.Change.BeforeTransaction,
    Ash.Resource.Change.Function,
    Ash.Resource.Preparation.AfterAction,
    Ash.Resource.Preparation.BeforeAction,
    Ash.Resource.Preparation.Function,
    Ash.Resource.Validation.Function,
    Ash.Resource.Validation.PreFlightAuthorization
  ]

  @relationship_changes [
    Ash.Resource.Change.ManageRelationship,
    Ash.Resource.Change.CascadeDestroy,
    Ash.Resource.Change.CascadeUpdate,
    Ash.Resource.Change.RelateActor
  ]

  @safe_default_callbacks [
    {Ash.UUID, :generate, 0},
    {Ash.UUIDv7, :generate, 0},
    {DateTime, :utc_now, 0}
  ]

  @safe_onetime_callbacks [
    AshOnetime.Codec.ActionResult,
    AshOnetime.Codec.JSON,
    AshOnetime.Codec.Resource
  ]

  @type reason ::
          {:invalid_destination_config, atom()}
          | {:destination_repo_mismatch, module()}
          | {:destination_repo_dynamic, module()}
          | {:destination_repo_not_postgres, module()}
          | {:destination_action_missing, module(), atom()}
          | {:destination_participant_required, module(), atom(), module()}
          | {:destination_participant_invalid, module()}
          | {:destination_participant_mismatch, module(), atom()}
          | {:destination_participant_cycle, module(), atom()}
          | {:destination_notifier_required, module(), atom(), module()}
          | {:destination_notifier_unstable, module(), atom(), module()}
          | {:destination_notifier_unwrapped, module(), atom(), module()}
          | {:destination_message_route_invalid, module(), atom()}
          | {:destination_append_message_route_invalid, module(), atom()}

  @spec manifest(map()) :: {:ok, Manifest.t()} | {:error, reason()}
  def manifest(%{repo: repo, domains: domains, checkpoint_resource: checkpoint} = config)
      when is_atom(repo) and is_list(domains) and is_atom(checkpoint) do
    message_routes = Map.get(config, :message_routes, [])

    with :ok <- validate_repo_module(repo),
         :ok <- AshReplicant.Append.validate_message_routes(config),
         {:ok, roots} <-
           root_actions(domains, checkpoint, message_routes, Map.get(config, :sink_kind)),
         {:ok, entries, onetime_prefixes_by_action, notifier_loads} <- walk_roots(roots, repo),
         :ok <- validate_onetime_entries(entries) do
      entries =
        entries
        |> Enum.uniq()
        |> Enum.sort_by(&entry_sort_key/1)

      digest =
        :crypto.hash(
          :sha256,
          :erlang.term_to_binary(
            {repo, entries, fingerprint_prefixes(onetime_prefixes_by_action), notifier_loads},
            [:deterministic]
          )
        )

      {:ok,
       %Manifest{
         repo: repo,
         entries: entries,
         onetime_prefixes_by_action: onetime_prefixes_by_action,
         notifier_loads: notifier_loads,
         digest: digest
       }}
    end
  rescue
    _error -> {:error, {:invalid_destination_config, :reflection_failed}}
  catch
    _kind, _reason -> {:error, {:invalid_destination_config, :reflection_failed}}
  end

  def manifest(_), do: {:error, {:invalid_destination_config, :shape}}

  @doc false
  @spec config_digest(map()) :: binary()
  def config_digest(config),
    do: :crypto.hash(:sha256, :erlang.term_to_binary(config, [:deterministic]))

  @doc false
  @spec code_modules(module(), Manifest.t()) :: {:ok, [module()]} | {:error, reason()}
  def code_modules(sink, %Manifest{} = manifest) when is_atom(sink) do
    modules =
      [sink, manifest | @core_code_modules]
      |> collect_modules(MapSet.new())
      |> then(fn modules ->
        Enum.reduce(manifest.entries, modules, fn entry, acc ->
          entry.resource
          |> resource_runtime_shape()
          |> collect_modules(acc)
        end)
      end)
      |> Enum.sort_by(&Atom.to_string/1)

    {:ok, modules}
  rescue
    _error -> {:error, {:invalid_destination_config, :code_fingerprint}}
  catch
    _kind, _reason -> {:error, {:invalid_destination_config, :code_fingerprint}}
  end

  @doc false
  @spec code_fingerprint([module()]) :: {:ok, binary()} | {:error, reason()}
  def code_fingerprint(modules) when is_list(modules) do
    fingerprints = Enum.map(modules, &{&1, module_fingerprint(&1)})
    {:ok, :crypto.hash(:sha256, :erlang.term_to_binary(fingerprints, [:deterministic]))}
  rescue
    _error -> {:error, {:invalid_destination_config, :code_fingerprint}}
  catch
    _kind, _reason -> {:error, {:invalid_destination_config, :code_fingerprint}}
  end

  @doc false
  @spec effective_dynamic_repo(module()) ::
          {:ok, atom() | pid()} | {:error, {:invalid_destination_config, atom()}}
  def effective_dynamic_repo(repo) when is_atom(repo) do
    identity = repo.get_dynamic_repo()

    if dynamic_repo_owned_by?(repo, identity) do
      {:ok, identity}
    else
      {:error, {:invalid_destination_config, :effective_repo}}
    end
  rescue
    _error -> {:error, {:invalid_destination_config, :effective_repo}}
  catch
    _kind, _reason -> {:error, {:invalid_destination_config, :effective_repo}}
  end

  # The ONE canonical data-layer binding pair for the admitted dynamic repo
  # (cross-vendor REL02 fix). The ADMITTED dynamic instance routes through
  # the PROCESS DICTIONARY (Ecto's dynamic-repo model — an instance name is
  # not a module and cannot be called; putting it in
  # `context.data_layer.repo` crashes delivery as `:instance.all/2`): the
  # config's `:dynamic_repo` key carries the admitted instance, and
  # `with_repo_binding/2` binds it around a transaction or read.
  # `action_context/1` carries the MODULE repo (or a host's declared
  # cross-module context) — always callable.
  @doc false
  @spec action_context(map()) :: %{data_layer: %{repo: module()}}
  def action_context(config),
    do: %{data_layer: Map.get(config, :data_layer_context, %{repo: config.repo})}

  @doc false
  @spec with_repo_binding(map(), (-> term())) :: term()
  def with_repo_binding(config, fun) do
    case admitted_repo(config) do
      nil ->
        # No explicit owned instance: run UNWRAPPED, honoring the caller's
        # own process binding (a console bound to the instance keeps reading
        # the right database; and a stored nil would poison Ecto 3.14's
        # get_dynamic_repo — nil is returned, not defaulted).
        fun.()

      instance ->
        previous = config.repo.put_dynamic_repo(instance)

        try do
          fun.()
        after
          config.repo.put_dynamic_repo(previous)
        end
    end
  end

  @doc false
  @spec transaction(map(), (-> term()), timeout() | nil) :: {:ok, term()} | {:error, term()}
  def transaction(config, fun, timeout \\ nil) do
    with_repo_binding(config, fn ->
      # Invoke the admitted resource's native transaction callback. Preserve
      # Repo rollback results and the caller's explicit notification policy.
      AshPostgres.DataLayer.transaction(config.checkpoint_resource, fun, timeout)
    end)
  end

  # The instance eligible for CROSS-PROCESS binding: an explicit
  # `:dynamic_repo` that is an OWNED dynamic instance of the repo AND is not
  # the module default (the default needs no binding; the admitting
  # process's sandbox checkout is process-local and must not leak into the
  # owner, the census, or the delivery processes).
  @doc false
  @spec admitted_repo(map()) :: atom() | pid() | nil
  def admitted_repo(config) do
    case Map.get(config, :dynamic_repo) do
      instance when instance != nil and instance != config.repo ->
        if dynamic_repo_owned_by?(config.repo, instance), do: instance

      _absent_or_default ->
        nil
    end
  end

  @doc false
  @spec preflight_onetime(Manifest.t(), atom() | pid()) ::
          :ok | {:error, {:invalid_destination_config, :onetime_store}}
  def preflight_onetime(%Manifest{} = manifest, dynamic_repo) do
    manifest.onetime_prefixes_by_action
    |> Map.values()
    |> List.flatten()
    |> Enum.reject(&match?({:context_tenant, _}, &1))
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn prefix, :ok ->
      case preflight_onetime_relations(dynamic_repo, prefix) do
        :ok -> {:cont, :ok}
        :error -> {:halt, {:error, {:invalid_destination_config, :onetime_store}}}
      end
    end)
  rescue
    _error -> {:error, {:invalid_destination_config, :onetime_store}}
  catch
    _kind, _reason -> {:error, {:invalid_destination_config, :onetime_store}}
  end

  @doc false
  @spec preflight_onetime_transaction(
          Manifest.t(),
          atom() | pid(),
          term(),
          module(),
          atom()
        ) ::
          :ok | {:error, {:invalid_destination_config, :onetime_store}}
  def preflight_onetime_transaction(
        %Manifest{} = manifest,
        dynamic_repo,
        tenant,
        resource,
        action
      )
      when is_atom(resource) and is_atom(action) do
    manifest.onetime_prefixes_by_action
    |> Map.get({resource, action}, [])
    |> Enum.flat_map(fn
      {:context_tenant, target} -> [target]
      _static -> []
    end)
    |> Enum.reduce_while(:ok, fn target, :ok ->
      opts = [
        tenant: Ash.ToTenant.to_tenant(tenant, target),
        data_layer_context: %{repo: dynamic_repo}
      ]

      with {:ok, store} <- AshOnetime.Store.Postgres.target(target, opts),
           :ok <- preflight_onetime_relations(store.dynamic_repo, store.prefix) do
        {:cont, :ok}
      else
        _failure -> {:halt, {:error, {:invalid_destination_config, :onetime_store}}}
      end
    end)
  rescue
    _error -> {:error, {:invalid_destination_config, :onetime_store}}
  catch
    _kind, _reason -> {:error, {:invalid_destination_config, :onetime_store}}
  end

  def preflight_onetime_transaction(_manifest, _dynamic_repo, _tenant, _resource, _action),
    do: {:error, {:invalid_destination_config, :onetime_store}}

  @doc false
  @spec dynamic_repo_owned_by?(module(), atom() | pid()) :: boolean()
  def dynamic_repo_owned_by?(repo, repo), do: true

  def dynamic_repo_owned_by?(repo, identity) when is_atom(identity) or is_pid(identity) do
    %{repo: owner} = Ecto.Repo.Registry.lookup(identity)
    owner == repo
  rescue
    _error -> false
  catch
    _kind, _reason -> false
  end

  def dynamic_repo_owned_by?(_repo, _identity), do: false

  @doc false
  def __after_compile__(env, _bytecode) do
    # A literal graph can be checked without reading a runtime slot. A
    # graph with runtime fields is checked by manifest/1 during activation.
    case Module.get_attribute(env.module, :ash_replicant_compile_config) do
      %{repo: _, domains: _, checkpoint_resource: _} = config ->
        case manifest(config) do
          {:ok, _manifest} ->
            :ok

          {:error, reason} ->
            raise CompileError,
              file: env.file,
              line: env.line,
              description: "unsafe AshReplicant destination: #{inspect(reason)}"
        end

      _runtime_graph ->
        :ok
    end
  end

  defp root_actions(domains, checkpoint, message_routes, sink_kind) do
    with {:ok, mapped_roots} <- mapped_root_actions(domains),
         {:ok, checkpoint_read} <- required_primary_action(checkpoint, :read),
         :ok <- required_named_action(checkpoint, :destroy, :operator_reset) do
      {:ok,
       mapped_roots ++
         [
           root_ref(checkpoint, checkpoint_read, :checkpoint),
           root_ref(checkpoint, :upsert, :checkpoint),
           root_ref(checkpoint, :operator_reset, :checkpoint)
         ] ++ message_root_actions(message_routes, sink_kind)}
    end
  end

  # C1 (ADR-0015): each message route is a manifest ROOT in its own right —
  # the sink drives the routed action directly (no declaring change module),
  # so the route's own trust boundary is this admission. The replay identity
  # is sink-fixed (the 6-axis identity; `participant` = the routed resource,
  # `:message` the invocation label) — a host never declares it.
  defp message_root_actions(message_routes, :append_log) do
    Enum.map(message_routes, fn {prefix, resource, action} ->
      {resource, action, :append_message, {:append_message_route, prefix}, :inherit, nil}
    end)
  end

  defp message_root_actions(message_routes, _state_mirror) do
    Enum.map(message_routes, fn {prefix, resource, action} ->
      {resource, action, :message, {:message_route, prefix}, :inherit,
       %ReplayIdentity{
         participant: resource,
         components: DestinationParticipant.operation_components() -- [:invocation]
       }}
    end)
  end

  # The checkpoint's operator-reset destroy is a library-written action in the same
  # Repo (the reset escape hatch); admitting it as a root keeps the manifest honest
  # about every action the library itself invokes. The sink never destroys mid-flight.
  defp required_named_action(resource, type, name) do
    if Enum.any?(Ash.Resource.Info.actions(resource), &(&1.name == name and &1.type == type)) do
      :ok
    else
      {:error, {:destination_action_missing, resource, name}}
    end
  end

  defp walk_roots(roots, repo) do
    Enum.reduce_while(roots, {:ok, [], %{}, %{}}, fn root,
                                                     {:ok, all_entries, prefixes_by_action,
                                                      all_loads} ->
      case walk([root], repo, %{}, %{}, [], %{}) do
        {:ok, _completed, entries, loads} ->
          accumulate_root(root, entries, loads, all_entries, prefixes_by_action, all_loads)

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
  end

  defp accumulate_root(root, entries, loads, all_entries, prefixes_by_action, all_loads) do
    {resource, action, _role, _source, _tenant_mode, _replay_identity} = root

    prefixes =
      entries
      |> Enum.filter(&is_map(&1.protection))
      |> Enum.map(&onetime_static_prefix/1)
      |> Enum.uniq()
      |> Enum.sort_by(&prefix_sort_key/1)

    prefixes_by_action =
      Map.update(
        prefixes_by_action,
        {resource, action},
        prefixes,
        &merge_prefixes(&1, prefixes)
      )

    case merge_notifier_loads(all_loads, loads) do
      {:ok, all_loads} -> {:cont, {:ok, entries ++ all_entries, prefixes_by_action, all_loads}}
      {:error, _reason} = error -> {:halt, error}
    end
  end

  # Each root walks with a fresh `completed` map, so an action reachable from
  # two roots is probed twice. Two probes that disagree prove the statement is
  # not reproducible even though each probe pair agreed with itself — a
  # slower-moving statefulness than `probe/3` can see, and the same fail-closed
  # verdict.
  defp merge_notifier_loads(existing, additional) do
    Enum.reduce_while(additional, {:ok, existing}, fn {key, bindings}, {:ok, acc} ->
      case Map.fetch(acc, key) do
        :error ->
          {:cont, {:ok, Map.put(acc, key, bindings)}}

        {:ok, ^bindings} ->
          {:cont, {:ok, acc}}

        {:ok, admitted} ->
          {resource, action} = key

          {:halt,
           {:error,
            {:destination_notifier_unstable, resource, action, divergent(admitted, bindings)}}}
      end
    end)
  end

  defp divergent(admitted, current) do
    (Map.keys(admitted) ++ Map.keys(current))
    |> Enum.uniq()
    |> Enum.sort_by(&Atom.to_string/1)
    |> Enum.find(&(Map.get(admitted, &1) != Map.get(current, &1)))
  end

  defp merge_active_source(active, key, source),
    do: Map.update(active, key, MapSet.new([source]), &MapSet.put(&1, source))

  # Snapshot fingerprints already include the protected entries. Keep their
  # existing prefix representation when hashing the manifest.
  defp fingerprint_prefixes(prefixes_by_action) do
    Map.new(prefixes_by_action, fn {key, prefixes} ->
      fingerprint =
        prefixes
        |> Enum.map(fn
          {:context_tenant, _resource} -> :context_tenant
          prefix -> prefix
        end)
        |> Enum.uniq()

      {key, fingerprint}
    end)
  end

  defp prefix_sort_key(nil), do: {0, ""}
  defp prefix_sort_key({:context_tenant, resource}), do: {1, resource}
  defp prefix_sort_key(prefix) when is_binary(prefix), do: {2, prefix}

  defp merge_prefixes(existing, additional) do
    existing
    |> Kernel.++(additional)
    |> Enum.uniq()
    |> Enum.sort_by(&prefix_sort_key/1)
  end

  defp mapped_root_actions(domains) do
    domains
    |> destination_resources()
    |> Enum.reduce_while({:ok, []}, fn resource, {:ok, roots} ->
      case mapped_resource_roots(resource) do
        {:ok, resource_roots} -> {:cont, {:ok, resource_roots ++ roots}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp destination_resources(domains) do
    domains
    |> AshReplicant.Resolver.domain_resources()
    |> Enum.filter(&replicant_destination_resource?/1)
  end

  # UNRESCUED twin of the resolver index's filter: a module whose reflection
  # raises fails the manifest (`:reflection_failed`) here, while the index
  # skips it — activation must never silently drop a declared resource.
  # Defensive depth: Ash.Domain's compile-time Spark verification makes the
  # stance unreachable through a well-formed domain; the enumeration-set pin
  # in destination_test.exs covers the reachable drift class.
  defp replicant_destination_resource?(resource),
    do: AshReplicant.Resource in Spark.extensions(resource)

  defp mapped_resource_roots(resource) do
    if Info.append_log?(resource) do
      append_resource_roots(resource)
    else
      mirror_resource_roots(resource)
    end
  end

  # ADR-0018: an append target's admitted graph is its primary read plus the ONE
  # immutable create action the sink appends through. It deliberately does NOT
  # demand a primary create or destroy — update, upsert, and destroy are never
  # delivery paths onto a log, so requiring them would push a host into
  # declaring exactly the mutating actions the ADR forbids.
  defp append_resource_roots(resource) do
    append = Info.replicant_append_action!(resource)

    with {:ok, read} <- required_primary_action(resource, :read),
         :ok <- required_named_action(resource, :create, append) do
      {:ok, [root_ref(resource, read, :mapped), root_ref(resource, append, :append)]}
    end
  end

  defp mirror_resource_roots(resource) do
    with {:ok, read} <- required_primary_action(resource, :read),
         {:ok, create} <- required_primary_action(resource, :create),
         {:ok, destroy} <- required_primary_action(resource, :destroy) do
      base = Enum.map([read, create, destroy], &root_ref(resource, &1, :mapped))

      base =
        if Info.history_scd2?(resource) do
          [
            root_ref(resource, Info.replicant_history_close_action!(resource), :history_close)
            | base
          ]
        else
          base
        end

      {:ok, base ++ provenance_roots(resource)}
    end
  end

  # S02 (ADR-0017): the snapshot mark, retire, and context-tenant scope actions
  # are sink-driven effect and admission sites like every other mapped action —
  # they must be in the admitted graph, tie out `touches_resources`, and be
  # walked for participants, or the protocol would reach the destination through
  # actions activation never inspected.
  defp provenance_roots(resource) do
    if Info.replicant_snapshot_provenance!(resource) do
      [
        {Info.replicant_snapshot_mark_action!(resource), :snapshot_mark},
        {Info.replicant_snapshot_retire_action!(resource), :snapshot_retire}
      ]
      |> Kernel.++(scope_root(resource))
      |> Enum.map(fn {name, source} -> root_ref(resource, name, source) end)
    else
      []
    end
  end

  defp scope_root(resource) do
    case Info.replicant_snapshot_tenant_scope_action(resource) do
      {:ok, name} when is_atom(name) and not is_nil(name) -> [{name, :snapshot_tenant_scope}]
      _absent -> []
    end
  end

  defp resource_runtime_shape(resource) do
    if function_exported?(resource, :spark_dsl_config, 0) do
      {resource, resource.spark_dsl_config()}
    else
      resource
    end
  end

  defp collect_modules(term, modules) when is_function(term) do
    module = term |> Function.info(:module) |> elem(1)
    MapSet.put(modules, module)
  end

  defp collect_modules(term, modules) when is_atom(term) do
    if module?(term), do: MapSet.put(modules, term), else: modules
  end

  defp collect_modules(term, modules) when is_list(term),
    do: Enum.reduce(term, modules, &collect_modules/2)

  defp collect_modules(term, modules) when is_tuple(term),
    do: term |> Tuple.to_list() |> collect_modules(modules)

  defp collect_modules(term, modules) when is_map(term) do
    term
    |> Map.to_list()
    |> Enum.reduce(modules, fn {key, value}, acc ->
      acc = collect_modules(key, acc)
      collect_modules(value, acc)
    end)
  end

  defp collect_modules(_term, modules), do: modules

  defp module?(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :module_info, 1)
  end

  defp module_fingerprint(module) do
    case :code.get_object_code(module) do
      {^module, bytecode, _path} -> :crypto.hash(:sha256, bytecode)
      :error -> module.module_info(:md5)
    end
  rescue
    _error -> :unavailable
  catch
    _kind, _reason -> :unavailable
  end

  defp required_primary_action(resource, type) do
    case Ash.Resource.Info.primary_action(resource, type) do
      nil -> {:error, {:destination_action_missing, resource, type}}
      action -> {:ok, action.name}
    end
  end

  defp walk([], _repo, _active, completed, entries, loads),
    do: {:ok, completed, entries, loads}

  defp walk(
         [
           {resource, action_name, role, source, tenant_mode, replay_identity}
           | rest
         ],
         repo,
         active,
         completed,
         entries,
         loads
       ) do
    key = {resource, action_name}
    protection = normalized_protection(resource, action_name)

    entry = %Entry{
      role: role,
      resource: resource,
      action: action_name,
      source: source,
      tenant_mode: tenant_mode,
      replay_identity: replay_identity,
      protection: protection
    }

    cond do
      Map.has_key?(active, key) ->
        # ANY re-entry into an on-stack (ancestor) action is a cycle —
        # cross-notifier declaration loops included. The walk's frontier is
        # sequential and `active` is the DFS path, so a sibling declaration
        # of an already-COMPLETED action terminates at the completed arm
        # below (redundant metadata, no cycle); only true back-edges land
        # here (diff-review F1: the earlier redundant-edge arm could only
        # ever fire on these, downgrading real cycles).
        {:error, {:destination_participant_cycle, resource, action_name}}

      Map.has_key?(completed, key) ->
        walk(rest, repo, active, completed, [entry | entries], loads)

      true ->
        with :ok <- validate_resource_repo(resource, repo),
             :ok <- validate_resource_identifiers(resource),
             %{} = action <- Ash.Resource.Info.action(resource, action_name),
             :ok <- validate_action_tenant_scoping(resource, action),
             {:ok, refs} <- inspect_action(resource, action, role == :message),
             {:ok, refs, all_refs, action_loads} <-
               validate_action_notifiers(resource, action, refs, source),
             :ok <- validate_touches(resource, action, refs),
             {:ok, completed, entries, loads} <-
               walk(
                 participant_roots(all_refs),
                 repo,
                 merge_active_source(active, key, source),
                 completed,
                 [entry | entries],
                 Map.put(loads, key, action_loads)
               ) do
          walk(rest, repo, active, Map.put(completed, key, true), entries, loads)
        else
          nil -> {:error, {:destination_action_missing, resource, action_name}}
          {:error, _reason} = error -> error
        end
    end
  end

  # D2 (U3): Ash runs the notifier-dependency PRE-LOAD read after every
  # successful create/destroy with NO notify gate — suppression covers
  # DISPATCH only (verified: the sink's bulk_create passes
  # return_notifications?: true, so need_notifications? keeps the pre-load
  # alive even under return_records?: false). A notifier whose load/2 returns
  # a non-empty statement triggers host reads INSIDE the sink's delivery
  # transaction, so it must declare a DestinationParticipant for the new
  # :notifier kind — the same trust model as tenant_mfa. The probe
  # (`AshReplicant.Destination.NotifierLoads.probe/3`) replicates ASH'S OWN
  # gate exactly: the optional-callback check first (a notifier implementing
  # the behavior WITHOUT load/2 imposes nothing), then Ash.Notifier.load/2
  # with non-empty = List.wrap(statement) != [].
  # `declared_by` is the module whose DestinationParticipant declaration
  # admitted THIS action into the walk: when that same module is a
  # load-carrying notifier, its declaration already covers the reads its
  # load statement triggers here — re-demanding on the referenced action
  # would regress infinitely (declare :read → visit :read → demand again).
  #
  # The statement is also BOUND here (issue #3): the fingerprint the manifest
  # carries comes from the SAME probe this validation uses, for EVERY notifier
  # — the empty-statement ones included, which is what makes a later
  # empty-to-non-empty flip visible at delivery. A notifier skipped by the
  # `declared_by` guard is still probed and bound: skipping the binding would
  # leave delivery seeing a notifier the manifest never recorded.
  defp validate_action_notifiers(resource, action, refs, declared_by) do
    resource
    |> NotifierLoads.notifiers(action)
    |> Enum.reduce_while({:ok, refs, refs, %{}}, fn notifier, {:ok, refs, all_refs, loads} ->
      case NotifierLoads.probe(resource, action, notifier) do
        {:ok, statement, fingerprint, routed?} ->
          validate_notifier(
            resource,
            action,
            refs,
            all_refs,
            Map.put(loads, notifier, fingerprint),
            %{notifier: notifier, statement: statement, routed?: routed?},
            declared_by
          )

        # A load/2 that will not reproduce its own statement pins nothing:
        # whatever the manifest recorded, delivery could be handed something
        # else. Rejected at admission rather than left to the delivery gate.
        :unstable ->
          {:halt, {:error, {:destination_notifier_unstable, resource, action.name, notifier}}}

        :error ->
          {:halt, {:error, {:destination_notifier_required, resource, action.name, notifier}}}
      end
    end)
  end

  # The probe faults name the FAULTING notifier (a raising load/2 or
  # destination_participants callback is this module's defect), never the
  # whole notifier list (cross-vendor finding).
  defp validate_notifier(
         resource,
         action,
         refs,
         all_refs,
         loads,
         %{notifier: notifier, statement: statement, routed?: routed?},
         declared_by
       ) do
    cond do
      # Unwrap the {:notifier, module} tag: a notifier-sourced entry's
      # declaration of the action it was probed on is the same logical edge
      # (the load genuinely triggers the resource's own read) — re-demanding it
      # would false-cycle for a context-INSENSITIVE uniform declaration
      # (diff-review F2). Everything else re-validates.
      declared_by in [notifier, {:notifier, notifier}] ->
        {:cont, {:ok, refs, all_refs, loads}}

      statement == [] ->
        {:cont, {:ok, refs, all_refs, loads}}

      # A load-carrying notifier MUST implement the participant behavior —
      # its declaration carries the trust (same model as tenant_mfa). Checked
      # BEFORE the wrapper so an undeclared notifier keeps naming the missing
      # declaration, which is the more useful diagnostic of the two.
      not participant?(notifier) ->
        {:halt, {:error, {:destination_notifier_required, resource, action.name, notifier}}}

      # A behavior attribute is not enough: a host can make the generated
      # callback overridable and replace it. The probe records whether BOTH
      # live `load/2` calls actually entered `verified_load/3`.
      not routed? ->
        {:halt, {:error, {:destination_notifier_unwrapped, resource, action.name, notifier}}}

      true ->
        case admit_notifier_participant(resource, action, notifier, refs, all_refs) do
          {:cont, {:ok, refs, all_refs}} -> {:cont, {:ok, refs, all_refs, loads}}
          {:halt, _error} = halt -> halt
        end
    end
  rescue
    _error -> {:halt, {:error, {:destination_notifier_required, resource, action.name, notifier}}}
  catch
    _kind, _reason ->
      {:halt, {:error, {:destination_notifier_required, resource, action.name, notifier}}}
  end

  # {:ok, :no_database} / empty refs ADMIT with nothing new: the load
  # statement's reads are often the resource's own already-admitted
  # read. Notifier-sourced refs join the WALK (the reads enter the
  # admitted graph) but NOT the host action's touches_resources
  # tie-out: a same-resource load read cannot be declared on a
  # `defaults [:read]` action — the tie-out is the ACTION-participant
  # contract (Rule 6).
  defp admit_notifier_participant(resource, action, notifier, refs, all_refs) do
    case inspect_provider(notifier, [], %Context{
           resource: resource,
           action: action.name,
           kind: :notifier
         }) do
      {:ok, refs_from_notifier} ->
        tagged = tag_notifier_refs(resource, action, notifier, refs_from_notifier)
        {:cont, {:ok, refs, all_refs ++ tagged}}

      {:error, _reason} = error ->
        {:halt, error}
    end
  end

  # Tag the edges so the declared_by guard recognizes a notifier-sourced
  # entry and skips re-probing the DECLARING notifier (its load genuinely
  # triggers the resource's own read — the same logical edge, not a new
  # one). The walk's cycle rule itself is source-blind: ANY re-entry into an
  # active action is a cycle.
  defp tag_notifier_refs(resource, action, notifier, refs_from_notifier) do
    refs_from_notifier
    # A notifier declaring the action it was probed ON is a SELF-EDGE — the
    # action is already in the graph by construction; the edge records "my
    # load reads this very action", redundant information, not a cycle of
    # distinct nodes (a context-insensitive uniform declaration produces
    # exactly this shape on the read probe).
    |> Enum.reject(fn {ref, _src} ->
      ref.resource == resource and ref.action == action.name
    end)
    |> Enum.map(fn {ref, _module} -> {ref, {:notifier, notifier}} end)
  end

  # EVERY admitted action — mapped roots, checkpoint, SCD2 close, and declared
  # auxiliary/participant actions — must keep its tenant scoping: `multitenancy
  # :bypass`/`:bypass_all` makes Ash ignore the inherited tenant on the write or
  # row match, defeating per-row tenant resolution on any participant effect.
  # (The compile-time ValidateActionMultitenancy covers sink-SELECTED actions;
  # this closes the declared-participant surface.)
  defp validate_action_tenant_scoping(resource, action) do
    # Map.get: generic actions carry no :multitenancy field at all (nothing to
    # bypass — they cannot write); only typed CRUD/close actions can.
    if Map.get(action, :multitenancy) in [:bypass, :bypass_all] do
      {:error, {:destination_action_tenant_bypass, resource, action.name}}
    else
      :ok
    end
  end

  defp participant_roots(refs) do
    Enum.map(refs, fn {%ActionRef{} = ref, ref_source} ->
      {
        ref.resource,
        ref.action,
        :auxiliary,
        ref_source,
        ref.tenant_mode,
        ref.replay_identity
      }
    end)
  end

  defp inspect_action(resource, action, message_root?) do
    context = %Context{
      resource: resource,
      action: action.name,
      kind: :manual,
      message_route?: message_root?
    }

    with {:ok, manual_refs} <- inspect_manual(action_implementation(action), context),
         {:ok, callback_refs} <- inspect_action_callbacks(action, context),
         {:ok, type_refs} <- inspect_action_types(resource, action),
         :ok <- inspect_tenant_resolver(resource, action),
         {:ok, change_refs} <-
           inspect_items(
             resource,
             action,
             Ash.Resource.Info.action_changes(resource, action),
             :change,
             message_root?
           ),
         {:ok, validation_refs} <-
           inspect_items(
             resource,
             action,
             action_validations(resource, action),
             :validation,
             message_root?
           ),
         {:ok, preparation_refs} <-
           inspect_items(
             resource,
             action,
             action_preparations(resource, action),
             :preparation,
             message_root?
           ) do
      {:ok,
       manual_refs ++
         callback_refs ++ type_refs ++ change_refs ++ validation_refs ++ preparation_refs}
    end
  end

  defp inspect_action_callbacks(action, context) do
    [:modify_query, :error_handler]
    |> Enum.map(&Map.get(action, &1))
    |> Enum.reduce_while({:ok, []}, fn callback, {:ok, refs} ->
      case inspect_callback(callback, %{context | kind: :callback}) do
        {:ok, found} -> {:cont, {:ok, refs ++ found}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp inspect_callback(nil, _context), do: {:ok, []}

  defp inspect_callback({module, function, args}, context)
       when is_atom(module) and is_atom(function) and is_list(args),
       do: inspect_provider(module, [function: function], context)

  defp inspect_callback(_callback, context),
    do: {:error, {:destination_participant_required, context.resource, context.action, Function}}

  defp inspect_action_types(resource, action) do
    fields =
      Ash.Resource.Info.attributes(resource) ++
        action.arguments ++
        accepted_attributes(resource, action) ++
        runtime_default_attributes(resource, action) ++
        Map.get(action, :metadata, []) ++ return_type(action)

    fields = Enum.uniq(fields)

    Enum.reduce_while(fields, {:ok, []}, fn field, {:ok, refs} ->
      context = %Context{resource: resource, action: action.name, kind: :type}

      with {:ok, found} <- inspect_type(field.type, Map.get(field, :constraints, []), context),
           {:ok, defaults} <- inspect_field_defaults(field, action, context) do
        {:cont, {:ok, refs ++ found ++ defaults}}
      else
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp accepted_attributes(resource, action) do
    action
    |> Map.get(:accept, [])
    |> List.wrap()
    |> Enum.map(&Ash.Resource.Info.attribute(resource, &1))
    |> Enum.reject(&is_nil/1)
  end

  defp runtime_default_attributes(resource, %{type: :create}) do
    resource
    |> Ash.Resource.Info.attributes()
    |> Enum.filter(&(not is_nil(&1.default) or not is_nil(&1.update_default)))
  end

  defp runtime_default_attributes(resource, %{type: :update}) do
    resource
    |> Ash.Resource.Info.attributes()
    |> Enum.filter(&(not is_nil(&1.update_default)))
  end

  defp runtime_default_attributes(resource, %{type: :destroy, soft?: true}) do
    resource
    |> Ash.Resource.Info.attributes()
    |> Enum.filter(&(not is_nil(&1.update_default)))
  end

  defp runtime_default_attributes(_resource, _action), do: []

  defp return_type(%{type: :action, returns: nil}), do: []

  defp return_type(%{type: :action} = action) do
    [%{type: action.returns, constraints: Map.get(action, :constraints, [])}]
  end

  defp return_type(_action), do: []

  defp inspect_type(type, constraints, context),
    do: inspect_type(type, constraints, context, %{})

  defp inspect_type({:array, type}, constraints, context, seen) do
    inspect_type(type, Keyword.get(constraints, :items, []), context, seen)
  end

  defp inspect_type(type, constraints, context, seen) do
    module = Ash.Type.get_type!(type)
    key = {module, constraints}

    if Map.has_key?(seen, key) do
      {:ok, []}
    else
      seen = Map.put(seen, key, true)

      with {:ok, own_refs} <- inspect_type_module(module, constraints, context),
           {:ok, nested_refs} <- inspect_referenced_types(module, constraints, context, seen) do
        {:ok, own_refs ++ nested_refs}
      end
    end
  end

  defp inspect_type_module(module, constraints, context) do
    if Ash.Type.builtin?(module),
      do: {:ok, []},
      else: inspect_provider(module, constraints, context)
  end

  defp inspect_referenced_types(module, constraints, context, seen) do
    references =
      if function_exported?(module, :referenced_types, 1),
        do: module.referenced_types(constraints),
        else: []

    Enum.reduce_while(references, {:ok, []}, fn {type, nested_constraints, _via}, {:ok, refs} ->
      case inspect_type(type, nested_constraints, context, seen) do
        {:ok, found} -> {:cont, {:ok, refs ++ found}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp inspect_field_defaults(%Ash.Resource.Attribute{} = field, %{type: :create}, context),
    do: inspect_defaults(field, [:default, :update_default], context)

  defp inspect_field_defaults(%Ash.Resource.Attribute{} = field, %{type: :update}, context),
    do: inspect_defaults(field, [:update_default], context)

  defp inspect_field_defaults(
         %Ash.Resource.Attribute{} = field,
         %{type: :destroy, soft?: true},
         context
       ),
       do: inspect_defaults(field, [:update_default], context)

  defp inspect_field_defaults(%Ash.Resource.Attribute{} = _field, _action, _context),
    do: {:ok, []}

  defp inspect_field_defaults(field, _action, context),
    do: inspect_defaults(field, [:default], context)

  defp inspect_defaults(field, keys, context) do
    keys
    |> Enum.map(&Map.get(field, &1))
    |> Enum.reduce_while({:ok, []}, fn default, {:ok, refs} ->
      case inspect_default(default, %{context | kind: :callback}) do
        {:ok, found} -> {:cont, {:ok, refs ++ found}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp inspect_default(nil, _context), do: {:ok, []}

  defp inspect_default(default, context) when is_function(default) do
    module = default |> Function.info(:module) |> elem(1)
    name = default |> Function.info(:name) |> elem(1)
    arity = default |> Function.info(:arity) |> elem(1)

    cond do
      {module, name, arity} in @safe_default_callbacks ->
        {:ok, []}

      generated_default?(module, name, context) ->
        {:error, {:destination_participant_required, context.resource, context.action, Function}}

      true ->
        inspect_provider(module, [function: name, arity: arity], context)
    end
  end

  defp inspect_default({module, function, args}, context)
       when is_atom(module) and is_atom(function) and is_list(args),
       do: inspect_provider(module, [function: function, arity: length(args)], context)

  defp inspect_default(_literal, _context), do: {:ok, []}

  defp generated_default?(module, name, context) do
    value = Atom.to_string(name)

    String.starts_with?(value, "-") or
      (module == context.resource and
         (String.starts_with?(value, "default_") or
            String.starts_with?(value, "update_default_")) and
         String.contains?(value, "_generated_"))
  end

  defp inspect_tenant_resolver(resource, action)
       when action.type in [:create, :update, :destroy] do
    if AshReplicant.Resource in Spark.extensions(resource) do
      inspect_tenant_mfa(Info.replicant_tenant_mfa(resource), resource, action)
    else
      :ok
    end
  end

  defp inspect_tenant_resolver(_resource, _action), do: :ok

  defp inspect_tenant_mfa(
         {:ok, {module, function, args}},
         resource,
         action
       )
       when is_atom(module) and is_atom(function) and is_list(args) do
    context = %Context{resource: resource, action: action.name, kind: :tenant_resolver}

    case inspect_provider(module, [function: function], context) do
      {:ok, []} -> :ok
      {:ok, _refs} -> {:error, {:destination_participant_invalid, module}}
      {:error, _reason} = error -> error
    end
  end

  defp inspect_tenant_mfa(_mfa, _resource, _action), do: :ok

  defp inspect_manual(nil, _context), do: {:ok, []}

  defp inspect_manual({AshOnetime.GenericAction, opts}, context) do
    with :ok <- validate_wrapper_protection(opts, context),
         {:ok, protection_refs} <- inspect_onetime_protection(context),
         {:ok, original_refs} <- inspect_manual(Keyword.get(opts, :original), context) do
      {:ok, protection_refs ++ original_refs}
    end
  end

  defp inspect_manual({module, opts}, context), do: inspect_provider(module, opts, context)

  defp inspect_manual(module, context) when is_atom(module),
    do: inspect_provider(module, [], context)

  defp inspect_manual(_other, context),
    do: {:error, {:destination_participant_required, context.resource, context.action, Function}}

  defp inspect_items(resource, action, items, kind, message_root?) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, refs} ->
      {module, opts, actual_kind} = item_module_opts(item, kind)

      context = %Context{
        resource: resource,
        action: action.name,
        kind: actual_kind,
        message_route?: message_root?
      }

      with {:ok, found} <- inspect_item(module, opts, context),
           {:ok, conditional} <- inspect_raw_items(Map.get(item, :where, []), context) do
        {:cont, {:ok, refs ++ found ++ conditional}}
      else
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp inspect_raw_items(items, context) do
    Enum.reduce_while(List.wrap(items), {:ok, []}, fn item, {:ok, refs} ->
      {module, opts} = raw_module_opts(item)

      case inspect_item(module, opts, %{context | kind: :validation}) do
        {:ok, found} -> {:cont, {:ok, refs ++ found}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp inspect_item(module, opts, context)
       when module in [Ash.Resource.Validation.All, Ash.Resource.Validation.Any] do
    inspect_raw_items(Keyword.get(opts, :validations, []), context)
  end

  defp inspect_item(Ash.Resource.Validation.Negate, opts, context) do
    inspect_raw_items([Keyword.get(opts, :validation)], context)
  end

  defp inspect_item(module, opts, context)
       when module in [Ash.Resource.Change.SetContext, Ash.Resource.Preparation.SetContext] do
    inspect_set_context(Keyword.get(opts, :context), module, context)
  end

  defp inspect_item(module, opts, context)
       when module in [AshOnetime.Change, AshOnetime.GenericAction] do
    case validate_wrapper_protection(opts, context) do
      :ok -> inspect_onetime_protection(context)
      {:error, _reason} = error -> error
    end
  end

  # `prepare build(...)` forwards its options straight into `Ash.Query.build/2`,
  # whose `context:` option can redirect `data_layer` — admit every other build
  # shape, reject a context-carrying one.
  defp inspect_item(Ash.Resource.Preparation.Build, opts, context) do
    if Keyword.has_key?(Keyword.get(opts, :options, []) || [], :context) do
      {:error,
       {:destination_participant_invalid, context.resource, context.action,
        Ash.Resource.Preparation.Build}}
    else
      {:ok, []}
    end
  end

  defp inspect_item(module, _opts, _context)
       when module in @safe_changes or module in @safe_validations or
              module in @safe_preparations,
       do: {:ok, []}

  defp inspect_item(module, opts, context) when module in @relationship_changes,
    do: relationship_refs(module, opts, context)

  defp inspect_item(module, opts, context) when module in @unsafe_function_modules,
    do: inspect_provider(module, opts, context)

  defp inspect_item(module, opts, context) when is_atom(module) do
    inspect_provider(module, opts, context)
  end

  # An MFA (dynamic) context cannot be inspected statically: it is admissible
  # ONLY through the DestinationParticipant escape hatch — the module behind the
  # MFA declares its effects like any other opaque module. A static map is
  # admitted only when it touches NONE of the sink-owned context keys:
  # `:data_layer`/`"data_layer"` redirects the destination; `:shared` is
  # promoted by Ash.Changeset.set_context over the whole context (so a nested
  # `shared.data_layer` redirects too); and `:ash_replicant_operation` is the
  # effect-once operation identity `DestinationParticipant.operation_key/2`
  # reads — a host SetContext over it would forge replay keys (every row minting
  # the first row's key and silently replaying its stored response).
  defp inspect_set_context({provider, _fun, _args}, _set_context_module, context)
       when is_atom(provider),
       do: inspect_provider(provider, [], context)

  defp inspect_set_context(context_value, set_context_module, context) do
    if safe_context?(context_value) do
      {:ok, []}
    else
      {:error,
       {:destination_participant_invalid, context.resource, context.action, set_context_module}}
    end
  end

  # :bulk_create is sink-adjacent framework state: the snapshot bulk path's
  # operation keys derive their per-row ordinal axis from
  # changeset.context[:bulk_create][:index], which the framework writes — a
  # host SetContext over it would alias every row of the batch onto ONE
  # operation key (the R1 replay-suppression class). Rejecting it at
  # admission keeps the axis non-host-controllable (security lens F1).
  @sink_owned_context_keys ~w(data_layer shared ash_replicant_operation bulk_create)a

  for key <- @sink_owned_context_keys do
    string_key = Atom.to_string(key)

    defp safe_context?(context) when is_map(context) and is_map_key(context, unquote(key)),
      do: false

    defp safe_context?(context)
         when is_map(context) and is_map_key(context, unquote(string_key)),
         do: false
  end

  defp safe_context?(context) when is_map(context), do: true
  defp safe_context?(_context), do: false

  defp inspect_provider(module, opts, context) when is_atom(module) do
    if participant?(module) do
      case module.destination_participants(opts, context) do
        {:ok, :no_database} -> {:ok, []}
        {:ok, {:actions, [_ | _] = refs}} -> validate_refs(refs, module)
        _other -> {:error, {:destination_participant_invalid, module}}
      end
    else
      {:error, {:destination_participant_required, context.resource, context.action, module}}
    end
  rescue
    _error -> {:error, {:destination_participant_invalid, module}}
  catch
    _kind, _reason -> {:error, {:destination_participant_invalid, module}}
  end

  defp inspect_provider(_module, _opts, context),
    do: {:error, {:destination_participant_required, context.resource, context.action, Function}}

  defp validate_refs(refs, module) do
    if Enum.all?(refs, fn
         %ActionRef{
           resource: resource,
           action: action,
           tenant_mode: :inherit,
           replay_identity: replay_identity
         }
         when is_atom(resource) and is_atom(action) ->
           valid_replay_identity?(replay_identity)

         _other ->
           false
       end) do
      {:ok, Enum.map(refs, &{&1, module})}
    else
      {:error, {:destination_participant_invalid, module}}
    end
  end

  defp valid_replay_identity?(nil), do: true

  defp valid_replay_identity?(%ReplayIdentity{components: [_ | _] = components, participant: p})
       when is_atom(p) and p not in [nil, true, false] do
    # Declarations stay 6-AXIS: the canonical component home minus the
    # sink-minted :invocation (D1/U3). The discriminator is sink-owned — a
    # host-declared axis would be a forgeable replay identity (the host
    # controls the changeset and could alias two invocations onto one key,
    # silently suppressing a declared effect — the exact R1 class), so the
    # host has nothing legitimate to declare about intra-change identity.
    components ==
      AshReplicant.DestinationParticipant.operation_components() -- [:invocation]
  end

  defp valid_replay_identity?(_other), do: false

  @doc false
  @spec validate_onetime_entries([Entry.t()]) :: :ok | {:error, reason()}
  def validate_onetime_entries(entries) do
    entries
    # Message-route entries validate regardless of protection presence —
    # an UNPROTECTED routed action is exactly the rejection the profile
    # exists to make (the claim is the standalone message's only dedup).
    |> Enum.filter(&(&1.role == :message or is_map(&1.protection)))
    |> Enum.reduce_while(:ok, fn entry, :ok ->
      case validate_onetime_entry(entry) do
        :ok -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  # C1 (ADR-0015): the message-route profile. Every routed action MUST be
  # protected — the claim is the standalone message's ONLY dedup — under the
  # closed shape: idempotency (a nonce gates WAL re-delivery wrongly and is
  # rejected), fail-closed store, the operation-key argument as the key, the
  # static message scope, the content digest as the EXACT fingerprint (the
  # replay-binding: same identity + different content halts, never replays
  # and never re-executes), a declared positive retention, and — on message
  # routes only — an optional external peer effect under three-state recovery.
  defp validate_onetime_entry(%Entry{
         role: :message,
         resource: resource,
         action: action_name,
         protection: protection
       }) do
    action = Ash.Resource.Info.action(resource, action_name)

    with true <- is_map(protection),
         true <- action.type == :create,
         true <- tenant_free_resource?(resource),
         true <- protection.strategy == :idempotency,
         true <- protection.on_definite_store_failure == :fail_closed,
         true <- valid_message_external?(protection),
         true <- protection.key == [{:argument, :operation_key}],
         true <- protection.scope == message_scope(resource),
         true <- message_fingerprint?(protection.fingerprint),
         true <- is_integer(protection.retention) and protection.retention > 0,
         true <- private_message_argument?(action, :operation_key),
         true <- private_message_argument?(action, :content_digest),
         true <- message_content_attribute?(resource),
         true <- valid_onetime_response?(protection.response),
         true <- effect_free_cache?() do
      :ok
    else
      _other -> {:error, {:destination_message_route_invalid, resource, action_name}}
    end
  end

  defp validate_onetime_entry(%Entry{
         role: :auxiliary,
         resource: resource,
         action: action_name,
         replay_identity: %ReplayIdentity{participant: participant} = replay_identity,
         protection: protection
       }) do
    action = Ash.Resource.Info.action(resource, action_name)

    with true <- valid_replay_identity?(replay_identity),
         true <- protection.strategy == :idempotency,
         true <- protection.commit == :with_action,
         true <- protection.on_definite_store_failure == :fail_closed,
         true <- is_nil(protection.external_effect),
         true <- protection.key == [{:argument, :operation_key}],
         true <- protection.scope == replay_scope(participant),
         true <- private_operation_key?(action),
         true <- valid_onetime_response?(protection.response),
         true <- effect_free_cache?() do
      :ok
    else
      _other -> {:error, {:destination_participant_invalid, AshOnetime.Resource}}
    end
  end

  defp validate_onetime_entry(%Entry{}),
    do: {:error, {:destination_participant_invalid, AshOnetime.Resource}}

  defp replay_scope(participant) do
    [
      {:static, "ash_replicant:destination-participant:1"},
      {:static, Atom.to_string(participant)}
    ]
  end

  defp message_scope(resource) do
    [
      {:static, "ash_replicant:message-route:1"},
      {:static, Atom.to_string(resource)}
    ]
  end

  # The DSL transformer normalizes the declared fingerprint keyword (an
  # `attributes: []` default rides along), so the EXACT-binding check reads
  # the normalized shape: the digest argument is the only fingerprinted
  # input and no attribute ever enters the replay binding.
  defp message_fingerprint?(fingerprint) when is_list(fingerprint) do
    Keyword.get(fingerprint, :arguments) == [:content_digest] and
      Keyword.get(fingerprint, :attributes, []) == []
  end

  defp message_fingerprint?(_other), do: false

  # A message carries no tenant and no per-row resolution surface, so a routed
  # resource must be callable WITHOUT one (no multitenancy, or a global?
  # block where the tenant is optional).
  defp tenant_free_resource?(resource) do
    case Ash.Resource.Info.multitenancy_strategy(resource) do
      nil -> true
      _strategy -> Ash.Resource.Info.multitenancy_global?(resource) == true
    end
  end

  defp valid_message_external?(%{external_effect: nil}), do: true

  defp valid_message_external?(%{external_effect: module}) when is_atom(module), do: true

  defp valid_message_external?(_other), do: false

  defp private_message_argument?(%{arguments: arguments}, name) do
    Enum.any?(arguments, fn argument ->
      argument.name == name and argument.public? == false and
        argument.allow_nil? == false and Ash.Type.get_type!(argument.type) == Ash.Type.String
    end)
  end

  defp private_message_argument?(_action, _name), do: false

  defp message_content_attribute?(resource) do
    case Ash.Resource.Info.attribute(resource, :content) do
      %{type: type} -> Ash.Type.get_type!(type) == Ash.Type.String
      _other -> false
    end
  end

  defp private_operation_key?(%{arguments: arguments}) do
    Enum.any?(arguments, fn argument ->
      argument.name == :operation_key and argument.public? == false and
        argument.allow_nil? == false and Ash.Type.get_type!(argument.type) == Ash.Type.String
    end)
  end

  defp private_operation_key?(_action), do: false

  defp onetime_static_prefix(%Entry{resource: resource}) do
    if Ash.Resource.Info.multitenancy_strategy(resource) == :context do
      {:context_tenant, resource}
    else
      AshPostgres.DataLayer.Info.schema(resource)
    end
  end

  defp preflight_onetime_relations(dynamic_repo, prefix) do
    claims = qualified_relation(prefix, "ash_onetime_idempotency_claims")
    responses = qualified_relation(prefix, "ash_onetime_response_payloads")

    sql = """
    SELECT
      to_regclass($1) IS NOT NULL,
      to_regclass($2) IS NOT NULL,
      EXISTS (
        SELECT 1
        FROM pg_inherits
        WHERE inhparent = to_regclass($2)
      )
    """

    case SQL.query(dynamic_repo, sql, [claims, responses], log: false, telemetry_event: nil) do
      {:ok, %{rows: [[true, true, true]]}} -> :ok
      _other -> :error
    end
  end

  defp qualified_relation(nil, relation), do: quote_ident(relation)

  defp qualified_relation(prefix, relation) when is_binary(prefix),
    do: quote_ident(prefix) <> "." <> quote_ident(relation)

  defp quote_ident(value), do: Sql.quote_identifier(value)

  defp valid_onetime_response?(%{codec: codec, classify: classifier})
       when is_atom(codec) and is_atom(classifier),
       do: true

  defp valid_onetime_response?(_response), do: false

  defp effect_free_cache?,
    do: Application.get_env(:ash_onetime, :cache, AshOnetime.Cache.None) == AshOnetime.Cache.None

  defp relationship_refs(module, opts, context) do
    relationship_name = Keyword.get(opts, :relationship)

    case Ash.Resource.Info.relationship(context.resource, relationship_name) do
      %{destination: destination} = relationship ->
        relationship_action_refs(module, opts, relationship, destination)

      _other ->
        {:error, {:destination_participant_invalid, module}}
    end
  end

  defp relationship_action_refs(Ash.Resource.Change.ManageRelationship, opts, relationship, _) do
    manage_opts = Keyword.get(opts, :opts, [])

    managed_relationship_refs(manage_opts, relationship)
  end

  defp relationship_action_refs(Ash.Resource.Change.RelateActor, _opts, relationship, _) do
    if relationship.type == :belongs_to do
      {:ok, []}
    else
      manage_opts =
        :append_and_remove
        |> Ash.Changeset.manage_relationship_opts()
        |> Keyword.put(:authorize?, false)

      managed_relationship_refs(manage_opts, relationship)
    end
  end

  defp relationship_action_refs(module, opts, relationship, destination) do
    type = if module == Ash.Resource.Change.CascadeDestroy, do: :destroy, else: :update

    action_name =
      Keyword.get(opts, :action) || Ash.Resource.Info.primary_action!(destination, type).name

    action = Ash.Resource.Info.action(destination, action_name)

    read_action =
      Keyword.get(opts, :read_action) ||
        Map.get(relationship, :read_action) ||
        Map.get(action || %{}, :atomic_upgrade_with) ||
        Ash.Resource.Info.primary_action!(destination, :read).name

    {:ok,
     [
       {%ActionRef{resource: destination, action: read_action}, :framework},
       {%ActionRef{resource: destination, action: action_name}, :framework}
     ]}
  end

  defp managed_relationship_refs(manage_opts, relationship) do
    helper = Ash.Changeset.ManagedRelationshipHelpers

    refs =
      [
        helper.on_match_destination_actions(manage_opts, relationship),
        helper.on_no_match_destination_actions(manage_opts, relationship),
        helper.on_missing_destination_actions(manage_opts, relationship),
        helper.on_lookup_update_action(manage_opts, relationship),
        helper.on_lookup_read_action(manage_opts, relationship)
      ]
      |> List.flatten()
      |> Enum.reject(&is_nil/1)
      |> Enum.map(&managed_action_ref(&1, relationship))
      |> Enum.uniq()

    {:ok, Enum.map(refs, &{&1, :framework})}
  rescue
    _error -> {:error, {:destination_participant_invalid, Ash.Resource.Change.ManageRelationship}}
  end

  defp managed_action_ref({:destination, action}, relationship),
    do: %ActionRef{resource: relationship.destination, action: action}

  defp managed_action_ref({:join, action, _keys}, relationship),
    do: %ActionRef{resource: relationship.through, action: action}

  defp validate_touches(resource, action, refs) do
    declared = action.touches_resources |> List.wrap() |> MapSet.new()

    discovered =
      refs |> Enum.map(fn {%ActionRef{} = ref, _source} -> ref.resource end) |> MapSet.new()

    if MapSet.equal?(declared, discovered) do
      :ok
    else
      {:error, {:destination_participant_mismatch, resource, action.name}}
    end
  end

  # Admission-time identifier hygiene (U3/D4): every identifier the walk reads
  # — the PGInfo schema/table (the truncate, wipe, and relation targets) and
  # the SCD2 window columns the on_truncate :close UPDATE interpolates — is
  # checked by the ONE quoting home's predicate. A control-char/empty
  # identifier is a misconfiguration and fails at ADMISSION (activation /
  # after-compile), never interpolating at effect time. Value-free: the reason
  # names the class, never the identifier.
  defp validate_resource_identifiers(resource) do
    identifiers =
      [
        AshPostgres.DataLayer.Info.schema(resource),
        AshPostgres.DataLayer.Info.table(resource)
        | scd2_window_columns(resource)
      ]

    # A NIL TABLE is itself a misconfiguration (table-less/polymorphic
    # resources cannot back a mirror): admission rejects it rather than
    # deferring to the effect-time raise (cross-vendor finding). A nil SCHEMA
    # is legitimate (the table is unqualified) and drops out of the scan.
    table = AshPostgres.DataLayer.Info.table(resource)

    identifiers = Enum.reject(identifiers, &is_nil/1)

    if is_binary(table) and Enum.all?(identifiers, &Sql.valid_identifier?/1) do
      :ok
    else
      {:error, {:invalid_destination_config, :identifier}}
    end
  end

  # The SCD2 window columns the raw close UPDATE touches (mirrors the column
  # derivation in Apply.Scd2): the close target column, the optional close
  # timestamp, and the optional current flag. Source columns (`attr.source`)
  # carry the same operator-trust boundary as table names.
  defp scd2_window_columns(resource) do
    if Info.history_scd2?(resource) do
      [
        window_source(Info.replicant_history_valid_to_lsn_attribute!(resource), resource),
        window_opt(Info.replicant_history_valid_to_timestamp_attribute(resource), resource),
        window_opt(Info.replicant_history_current_attribute(resource), resource)
      ]
    else
      []
    end
  end

  defp window_source(attr, resource) when is_atom(attr) do
    case Ash.Resource.Info.attribute(resource, attr) do
      %{source: source} when not is_nil(source) -> to_string(source)
      _other -> to_string(attr)
    end
  end

  defp window_opt({:ok, attr}, resource) when is_atom(attr),
    do: window_source(attr, resource)

  defp window_opt(_missing, _resource), do: nil

  defp validate_resource_repo(resource, repo) do
    raw = DslExtension.get_opt(resource, [:postgres], :repo, nil, false)
    configured = DslExtension.get_opt(resource, [:postgres], :repo, nil, true)

    cond do
      Ash.Resource.Info.data_layer(resource) != AshPostgres.DataLayer ->
        {:error, {:destination_repo_not_postgres, resource}}

      is_function(raw) or is_function(configured) ->
        {:error, {:destination_repo_dynamic, resource}}

      raw != repo ->
        {:error, {:destination_repo_mismatch, resource}}

      AshPostgres.DataLayer.Info.repo(resource, :read) != repo ->
        {:error, {:destination_repo_mismatch, resource}}

      AshPostgres.DataLayer.Info.repo(resource, :mutate) != repo ->
        {:error, {:destination_repo_mismatch, resource}}

      true ->
        :ok
    end
  end

  defp validate_repo_module(repo) do
    Code.ensure_loaded(repo)

    behaviours = repo.__info__(:attributes) |> Keyword.get_values(:behaviour) |> List.flatten()

    cond do
      AshPostgres.Repo not in behaviours ->
        {:error, {:invalid_destination_config, :repo}}

      repo.__adapter__() != Ecto.Adapters.Postgres ->
        {:error, {:invalid_destination_config, :adapter}}

      true ->
        :ok
    end
  rescue
    _error -> {:error, {:invalid_destination_config, :repo}}
  end

  defp action_validations(resource, action) do
    global =
      if action.type in [:read, :create, :update, :destroy],
        do: Ash.Resource.Info.validations(resource, action.type),
        else: []

    global ++ Map.get(action, :validations, [])
  end

  defp action_preparations(resource, %{type: :read} = action),
    do: Ash.Resource.Info.preparations(resource, :read) ++ Map.get(action, :preparations, [])

  defp action_preparations(resource, %{type: :action} = action),
    do: Ash.Resource.Info.preparations(resource, :action) ++ Map.get(action, :preparations, [])

  defp action_preparations(_resource, _action), do: []

  defp item_module_opts(item, fallback_kind) do
    kind =
      Enum.find([:change, :validation, :preparation], fallback_kind, fn field ->
        not is_nil(Map.get(item, field))
      end)

    value = Map.get(item, kind)

    case value do
      {module, opts} when is_atom(module) and is_list(opts) -> {module, opts, kind}
      module when is_atom(module) -> {module, [], kind}
      _other -> {Function, [], kind}
    end
  end

  defp raw_module_opts({module, opts}) when is_atom(module) and is_list(opts),
    do: {module, opts}

  defp raw_module_opts(module) when is_atom(module), do: {module, []}
  defp raw_module_opts(_other), do: {Function, []}

  defp participant?(module) do
    behaviours = module.__info__(:attributes) |> Keyword.get_values(:behaviour) |> List.flatten()

    function_exported?(module, :destination_participants, 2) and
      DestinationParticipant in behaviours
  rescue
    _error -> false
  end

  defp action_implementation(%{type: :action} = action), do: Map.get(action, :run)
  defp action_implementation(action), do: Map.get(action, :manual)

  defp validate_wrapper_protection(opts, context) do
    declared = AshOnetime.Resource.Info.protection(context.resource, context.action)

    if declared && Keyword.get(opts, :protection) == declared do
      :ok
    else
      {:error, {:destination_participant_invalid, AshOnetime.Resource}}
    end
  end

  defp inspect_onetime_protection(context) do
    case AshOnetime.Resource.Info.protection(context.resource, context.action) do
      # C1: an external peer effect is the message-route class (ADR-0015) —
      # admitted there and ONLY there; every other context keeps the
      # rejection (a row-mirror auxiliary must stay local).
      %{external_effect: external_effect} when not is_nil(external_effect) ->
        if context.message_route? do
          protection = AshOnetime.Resource.Info.protection(context.resource, context.action)
          protection |> onetime_callback_modules() |> inspect_onetime_callbacks(context)
        else
          {:error, {:destination_participant_invalid, external_effect}}
        end

      protection when is_map(protection) ->
        protection
        |> onetime_callback_modules()
        |> inspect_onetime_callbacks(context)

      _other ->
        {:error, {:destination_participant_invalid, AshOnetime.Resource}}
    end
  end

  defp inspect_onetime_callbacks(callbacks, context) do
    Enum.reduce_while(callbacks, {:ok, []}, fn {module, opts}, {:ok, refs} ->
      case inspect_onetime_callback(module, opts, %{context | kind: :callback}) do
        {:ok, found} -> {:cont, {:ok, refs ++ found}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp onetime_callback_modules(protection) do
    scope_modules =
      for {:tenant, module} <- List.wrap(protection.scope), do: {module, [function: :resolve]}

    key_modules =
      protection.key
      |> List.wrap()
      |> Enum.flat_map(fn
        {:verified, _name, module} -> [{module, [function: :verify]}]
        {:minted, module} -> [{module, [function: :mint]}]
        _source -> []
      end)

    response_modules =
      case protection.response do
        %{codec: codec, classify: classifier} ->
          [{codec, [function: :encode]}, {classifier, [function: :classify]}]

        _other ->
          []
      end

    Enum.uniq(scope_modules ++ key_modules ++ response_modules)
  end

  defp inspect_onetime_callback(module, _opts, _context)
       when module in @safe_onetime_callbacks,
       do: {:ok, []}

  defp inspect_onetime_callback(module, opts, context),
    do: inspect_provider(module, opts, context)

  defp normalized_protection(resource, action) do
    case AshOnetime.Resource.Info.protection(resource, action) do
      nil -> nil
      protection -> normalize_structural(protection)
    end
  end

  defp normalize_structural(%_module{} = struct) do
    struct
    |> Map.from_struct()
    |> Map.delete(:__spark_metadata__)
    |> normalize_structural()
  end

  defp normalize_structural(map) when is_map(map) do
    Map.new(map, fn {key, value} -> {key, normalize_structural(value)} end)
  end

  defp normalize_structural(list) when is_list(list), do: Enum.map(list, &normalize_structural/1)

  defp normalize_structural(tuple) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> Enum.map(&normalize_structural/1) |> List.to_tuple()

  defp normalize_structural(other), do: other

  defp root_ref(resource, action, role),
    do: {resource, action, role, :framework, :inherit, nil}

  defp entry_sort_key(entry) do
    {
      Atom.to_string(entry.resource),
      Atom.to_string(entry.action),
      Atom.to_string(entry.role),
      inspect(entry.source),
      :erlang.term_to_binary(entry.replay_identity),
      :erlang.term_to_binary(entry.protection)
    }
  end
end

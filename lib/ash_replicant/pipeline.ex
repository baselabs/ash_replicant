# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.Pipeline do
  @module_type {:custom, AshReplicant.Options, :module_name, []}
  @macro_options [
    otp_app: [type: :atom, required: true, doc: "Application that configures the pipeline."],
    sink: [type: @module_type, required: true, doc: "The pipeline's generated sink."]
  ]

  @moduledoc """
  The generated operator wiring: a host supervisor for one sink's pipeline owner.

      defmodule MyApp.Replicant.Pipeline do
        use AshReplicant.Pipeline, otp_app: :my_app, sink: MyApp.Replicant.Sink
      end

  Add it to the application's children once and never touch it again:

      children = [
        MyApp.Repo,
        MyApp.Replicant.Pipeline
      ]

  `mix ash_replicant.install` generates exactly the three lines above; the
  behavior lives here so a host never hand-rolls (and never drifts from) the
  lifecycle contract in
  [ADR-0014](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0014-internal-trust-and-lifecycle-ownership.md).

  ## A fresh install starts nothing

  The connection, table set, and source identity are facts only the operator
  has, so a freshly installed pipeline supervises NOTHING until they are
  configured:

      config :my_app, MyApp.Replicant.Pipeline,
        connection: [hostname: "standby.example.com", database: "source_db"],
        publication: "shop_orders_pub",
        source_identity: [system_identifier: "7378697629483820647", database: "source_db"],
        go_forward_only: true

  Absent, `nil`, `false`, and `[]` all mean "not configured" — the supervisor
  boots with zero children, so a blank install compiles and runs. Configured
  pipelines use the same option schema as `AshReplicant.start_link/1`.
  Set `origin: :none` in this configuration to stream local changes only.

  ## A half-configured pipeline fails closed

  A configuration missing `:connection`, `:source_identity`, or the decoder
  table-set key (`:publication` or `:replication_sets`) raises an error.
  Unsupported decoder values, removed options, and a conflicting `sink:`
  also raise before the supervisor starts a pipeline.

  Those messages name the missing KEYS and never their values — pipeline
  configuration carries connection credentials, and the value-free rule covers
  this boundary like every other.

  ## Restart posture

  The pipeline supervisor is `:permanent`; the owner inside it is `:temporary`
  (`AshReplicant.PipelineOwner.child_spec/1`). A halt is a permanent decision, so
  a halted owner is not restarted into a source it already refused — the
  supervisor simply stays up with no children until the operator acts.

  ## Options

  The macro raises a value-free `ArgumentError` naming the option when
  `:otp_app` or `:sink` is missing.

  #{Spark.Options.docs(@macro_options)}
  """

  @required_options [:connection, :source_identity]

  @table_set_keys AshReplicant.SourceSet.table_set_keys()

  alias AshReplicant.{Options, SourceSet}

  @doc false
  defmacro __using__(opts) do
    opts = Options.macro_options!(opts, @macro_options, __CALLER__, __MODULE__)
    otp_app = Keyword.fetch!(opts, :otp_app)
    sink = Keyword.fetch!(opts, :sink)

    quote do
      use Supervisor

      @ash_replicant_otp_app unquote(otp_app)
      @ash_replicant_sink unquote(sink)

      @doc false
      def __ash_replicant_pipeline__, do: true

      @doc """
      Start the pipeline supervisor. Supervises nothing until
      `config #{inspect(unquote(otp_app))}, #{inspect(__MODULE__)}` supplies the
      operator's connection facts.
      """
      def start_link(init_arg \\ []) do
        Supervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
      end

      @impl Supervisor
      def init(_init_arg) do
        Supervisor.init(children(), strategy: :one_for_one)
      end

      @doc """
      The child specs this pipeline supervises: one `:temporary`
      `AshReplicant.PipelineOwner`, or none while unconfigured.

      Raises when the configuration is present but incomplete.
      """
      def children do
        AshReplicant.Pipeline.children(
          @ash_replicant_otp_app,
          __MODULE__,
          @ash_replicant_sink
        )
      end

      @doc """
      The admitted owner start options — `:not_configured`, or `{:ok, options}`
      with this module's declared sink injected.

      Raises when the configuration is present but incomplete, or names a
      different sink.
      """
      def start_options do
        AshReplicant.Pipeline.start_options(
          @ash_replicant_otp_app,
          __MODULE__,
          @ash_replicant_sink
        )
      end
    end
  end

  @doc false
  @spec generated?(module()) :: boolean()
  def generated?(module) when is_atom(module) do
    if Code.loaded?(module) do
      function_exported?(module, :__ash_replicant_pipeline__, 0)
    else
      module
      |> Atom.to_charlist()
      |> Kernel.++(~c".beam")
      |> :code.where_is_file()
      |> generated_beam?()
    end
  end

  def generated?(_module), do: false

  defp generated_beam?(:non_existing), do: false

  defp generated_beam?(path) do
    case :beam_lib.chunks(path, [:exports]) do
      {:ok, {_module, [exports: exports]}} ->
        {:__ash_replicant_pipeline__, 0} in exports

      _unreadable ->
        false
    end
  end

  @doc false
  @spec children(atom(), module(), module()) :: [Supervisor.child_spec()]
  def children(otp_app, module, sink) do
    case start_options(otp_app, module, sink) do
      :not_configured -> []
      {:ok, options} -> [Supervisor.child_spec({AshReplicant.PipelineOwner, options}, [])]
    end
  end

  @doc false
  @spec start_options(atom(), module(), module()) :: :not_configured | {:ok, keyword()}
  def start_options(otp_app, module, sink) do
    case Application.get_env(otp_app, module) do
      configured when configured in [nil, false, []] ->
        :not_configured

      configured ->
        if Keyword.keyword?(configured) do
          {:ok, admit(configured, otp_app, module, sink)}
        else
          raise ArgumentError, non_keyword_message(otp_app, module)
        end
    end
  end

  defp admit(options, otp_app, module, sink) do
    :ok = require_options!(options, otp_app, module)
    :ok = admit_sink!(options, module, sink)

    options = Keyword.put_new(options, :sink, sink)

    case SourceSet.validate_start_options(options) do
      :ok ->
        options

      {:error, {reason, field}} ->
        raise ArgumentError, "#{inspect(module)} has #{reason} #{inspect(field)}"
    end
  end

  defp require_options!(options, otp_app, module) do
    case AshReplicant.SourceSet.invalid_option(options) do
      nil ->
        decoder = Keyword.get(options, :decoder, :pgoutput)
        required = @required_options ++ [@table_set_keys[decoder]]

        case Enum.reject(required, &supplied?(options, &1)) do
          [] -> :ok
          missing -> raise ArgumentError, missing_message(missing, otp_app, module)
        end

      :decoder ->
        raise ArgumentError, unknown_decoder_message(otp_app, module)

      key ->
        raise ArgumentError,
              "#{inspect(module)} is configured with unsupported option #{inspect(key)}."
    end
  end

  defp unknown_decoder_message(otp_app, module) do
    {decoders, keys} =
      @table_set_keys
      |> Enum.map(fn {decoder, key} -> {inspect(decoder), "#{key}:"} end)
      |> Enum.unzip()

    """
    #{inspect(module)} is configured with a :decoder value AshReplicant does not admit.

    The admitted decoders are #{Enum.join(decoders, ", ")}; the \
    table-set key follows the decoder (#{Enum.join(keys, ", ")}):

        config #{inspect(otp_app)}, #{inspect(module)},
          connection: [hostname: "...", database: "..."],
          decoder: :pglogical,
          replication_sets: ["default"],
          source_identity: [system_identifier: "...", database: "..."]

    The configured value is never shown: it may carry anything at all.
    """
  end

  # A key present but empty is not supplied: `publication: ""` would reach
  # activation as a config error far from the operator who wrote it.
  defp supplied?(options, key) do
    case Keyword.fetch(options, key) do
      {:ok, value} when value in [nil, false, "", []] -> false
      {:ok, _value} -> true
      :error -> false
    end
  end

  defp admit_sink!(options, module, sink) do
    case Keyword.fetch(options, :sink) do
      :error -> :ok
      {:ok, ^sink} -> :ok
      {:ok, other} -> raise ArgumentError, sink_message(module, sink, other)
    end
  end

  defp missing_message(missing, otp_app, module) do
    # The per-decoder rule renders FROM the derived map, so the prose can
    # never lag the structure it explains.
    rule =
      @table_set_keys
      |> Enum.map_join(", ", fn {decoder, key} -> "`#{key}:` for #{decoder}" end)

    """
    #{inspect(module)} is configured but incomplete: #{inspect(missing)} missing.

    AshReplicant will not supervise a partially-configured pipeline — an owner that \
    never starts is a silent outage, not a safe default. Supply every required key \
    (the table-set key follows the configured decoder: #{rule}):

        config #{inspect(otp_app)}, #{inspect(module)},
          connection: [hostname: "...", database: "..."],
          publication: "...",
          source_identity: [system_identifier: "...", database: "..."]

    Only the PRESENCE of each key is checked here; the values are never read, \
    inspected, or logged.
    """
  end

  defp non_keyword_message(otp_app, module) do
    """
    #{inspect(module)} is configured with a value that is not a keyword list.

    Pipeline start options are the keyword list handed to \
    `AshReplicant.PipelineOwner`:

        config #{inspect(otp_app)}, #{inspect(module)},
          connection: [hostname: "...", database: "..."],
          publication: "...",
          source_identity: [system_identifier: "...", database: "..."]

    The offending value is not shown: pipeline configuration carries connection \
    credentials.
    """
  end

  defp sink_message(module, declared, _configured) do
    """
    #{inspect(module)} declares sink #{inspect(declared)}, but its configuration sets a \
    different `sink:` value.

    One generated pipeline supervises one sink's owner, and the declared sink is what \
    fixes the replication slot this pipeline serves. Remove the `sink:` key from \
    configuration, or generate a second pipeline for the other sink:

        mix ash_replicant.install --sink MyApp.OtherSink --pipeline #{inspect(module)}.Secondary
    """
  end
end

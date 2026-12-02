# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.SourceSet do
  @moduledoc """
  The decoder-scoped source table set (ADR-0026 and ADR-0027): the ONE
  admission home deciding which table-set key names the source's published
  tables for the adapter's census, contract manifest, and doctor.

  The default `:pgoutput` decoder uses `publication:`; `:pglogical` uses
  `replication_sets:`. The census needs the table set before transport
  startup. Replicant validates the same transport options for activation and
  doctor, including the decoder, identifiers and cross-decoder constraints.

  Activation and doctor check Replicant's supported source releases before
  querying any decoder-specific catalogs.
  """

  alias Replicant.Config

  @table_set_keys %{pgoutput: :publication, pglogical: :replication_sets}
  @decoders Map.keys(@table_set_keys)
  @removed_options [:tables, :allow_keyless_tables, :schema_check_interval]

  @table_set_type {:or, [:string, {:list, :string}]}
  # Delegate the nested transport settings to Replicant.Config.
  @transport_settings {:or, [{:list, :any}, {:in, [nil]}]}
  @transport_options [
    connection: [
      type: {:list, :any},
      doc: "Required Postgrex connection options for the source."
    ],
    publication: [type: @table_set_type, doc: "One or more pgoutput publications."],
    decoder: [type: {:in, [:pgoutput, :pglogical]}, doc: "Defaults to pgoutput."],
    replication_sets: [type: @table_set_type, doc: "One or more pglogical replication sets."],
    origin: [
      type: {:in, [:any, :none]},
      doc: "Stream all (`:any`) or local (`:none`) origins. Default varies by decoder."
    ],
    go_forward_only: [
      type: :any,
      doc: "Set to true to start go-forward without a backfill. Other values are false."
    ],
    snapshot: [
      type: {:or, [:boolean, {:list, :any}]},
      doc: "V1 snapshot flag or incremental snapshot options."
    ],
    messages: [type: :boolean, doc: "Enable logical messages on a message-capable sink."],
    batch_delivery: [
      type: @transport_settings,
      doc: "Sink-owned Replicant batch delivery options. Nil disables batching."
    ],
    streaming: [
      type: @transport_settings,
      doc: "Replicant in-flight transaction streaming options. Nil disables streaming."
    ],
    max_inflight_lag: [
      type: :pos_integer,
      doc: "Byte budget for queued replication payload and, separately, retained payload."
    ],
    receive_timeout: [
      type: {:or, [{:in, [:infinity]}, {:in, 2..4_294_967_295}]},
      doc: "Receive watchdog in milliseconds (2 to 4,294,967,295). Defaults to `:infinity` (off)."
    ],
    max_command_retries: [type: :non_neg_integer, doc: "Replication command retry budget."],
    failover: [type: :boolean, doc: "Enable a PostgreSQL failover replication slot."]
  ]

  # The sink can report an upgrade requirement before the identity and connection
  # are required by their respective admission steps.
  @start_options [
                   sink: [type: :module, required: true, doc: "Generated AshReplicant sink."],
                   source_identity: [
                     type: :keyword_list,
                     doc: "Required expected PostgreSQL system_identifier and database."
                   ],
                   census: [type: :keyword_list, doc: "Continuous invariant census options."]
                 ] ++ @transport_options

  @replicant_option_keys Keyword.keys(@transport_options)

  @doc false
  def options_docs, do: Spark.Options.docs(@start_options)

  @doc false
  def validate_start_options(opts) do
    case AshReplicant.Options.validate(opts, @start_options) do
      {:ok, _opts} -> :ok
      {:error, _problem} = error -> error
    end
  end

  @doc false
  def start_error({_reason, :sink}), do: :sink_required
  def start_error({_reason, :source_identity}), do: :source_identity_required
  def start_error({_reason, :census}), do: :census_options_invalid
  def start_error(_problem), do: :config_invalid

  defstruct decoder: :pgoutput,
            publication: nil,
            replication_sets: nil,
            origin: nil

  @type decoder :: :pgoutput | :pglogical
  @type origin :: :any | :none

  @type t :: %__MODULE__{
          decoder: decoder(),
          publication: [String.t()] | nil,
          replication_sets: [String.t()] | nil,
          origin: origin() | nil
        }

  @doc false
  @spec invalid_option(keyword()) :: atom() | nil
  def invalid_option(opts) do
    if Keyword.get(opts, :decoder, :pgoutput) in @decoders do
      Enum.find(@removed_options, &Keyword.has_key?(opts, &1))
    else
      :decoder
    end
  end

  @doc false
  @spec transport_options(keyword(), module(), String.t()) :: keyword()
  def transport_options(opts, sink, slot_name) do
    opts
    |> Keyword.take(@replicant_option_keys ++ @removed_options)
    |> Keyword.merge(slot_name: slot_name, sink: sink)
    |> Keyword.replace_lazy(:go_forward_only, &(&1 == true))
    |> default_messages(sink)
  end

  # A routed sink opts into pgoutput messages unless the caller sets the flag.
  defp default_messages(opts, sink) do
    if function_exported?(sink, :handle_message, 2),
      do: Keyword.put_new(opts, :messages, true),
      else: opts
  end

  @doc false
  @spec normalize(keyword(), module(), String.t()) :: {:ok, t()} | {:error, atom()}
  def normalize(opts, sink, slot_name) do
    with :ok <- reject_empty_table_set(opts),
         {:ok, config} <-
           opts |> transport_options(sink, slot_name) |> Config.validate() do
      {:ok,
       %__MODULE__{
         decoder: config.decoder,
         publication: config.publication,
         replication_sets: config.replication_sets,
         origin: config.origin
       }}
    else
      {:error, %Replicant.Error{reason: reason}} -> {:error, reason}
      {:error, _reason} = error -> error
    end
  end

  # An explicitly empty table set has the same public reason as an absent one.
  defp reject_empty_table_set(opts) do
    decoder = Keyword.get(opts, :decoder, :pgoutput)
    key = @table_set_keys[decoder]

    if Keyword.get(opts, key) in ["", []], do: {:error, :config_invalid}, else: :ok
  end

  @doc """
  Which member of the set names the census's table set — the one fact the
  per-decoder census collection branches on.
  """
  @spec census_member(t()) :: {:publication, [String.t()]} | {:replication_sets, [String.t()]}
  def census_member(%__MODULE__{decoder: :pgoutput, publication: publication}),
    do: {:publication, publication}

  def census_member(%__MODULE__{decoder: :pglogical, replication_sets: sets}),
    do: {:replication_sets, sets}

  @doc false
  @spec table_set_keys() :: %{optional(atom()) => atom()}
  def table_set_keys, do: @table_set_keys

  @doc false
  @spec default_origin(decoder()) :: origin()
  def default_origin(:pgoutput), do: :any
  def default_origin(:pglogical), do: :none

  @doc false
  @spec check_supported_release(term()) :: :ok | {:error, :source_release_unsupported}
  def check_supported_release(version) do
    if Replicant.supported_server_version?(version),
      do: :ok,
      else: {:error, :source_release_unsupported}
  end

  @doc false
  @spec check_supported_release(term(), t()) ::
          :ok | {:error, :source_release_unsupported | :origin_unsupported}
  def check_supported_release(version, %__MODULE__{} = source_set) do
    with :ok <- check_supported_release(version) do
      case source_set do
        %__MODULE__{decoder: :pgoutput, origin: :none} when version < 160_000 ->
          {:error, :origin_unsupported}

        %__MODULE__{} ->
          :ok
      end
    end
  end
end

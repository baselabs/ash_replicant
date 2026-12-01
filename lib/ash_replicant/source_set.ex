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

  @table_set_keys %{pgoutput: :publication, pglogical: :replication_sets}
  @decoders Map.keys(@table_set_keys)
  @removed_options [:tables, :allow_keyless_tables, :schema_check_interval]

  @replicant_option_keys [
    :connection,
    :publication,
    :decoder,
    :replication_sets,
    :go_forward_only,
    :snapshot,
    :messages,
    :batch_delivery,
    :streaming,
    :max_inflight_lag,
    :max_command_retries,
    :failover
  ]

  defstruct decoder: :pgoutput,
            publication: nil,
            replication_sets: nil

  @type t :: %__MODULE__{
          decoder: :pgoutput | :pglogical,
          publication: [String.t()] | nil,
          replication_sets: [String.t()] | nil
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
    case opts |> transport_options(sink, slot_name) |> Replicant.Config.validate() do
      {:ok, %{decoder: decoder, publication: publication, replication_sets: replication_sets}} ->
        {:ok,
         %__MODULE__{
           decoder: decoder,
           publication: publication,
           replication_sets: replication_sets
         }}

      {:error, %Replicant.Error{reason: reason}} ->
        {:error, reason}

      {:error, reason} ->
        {:error, reason}
    end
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
  @spec check_supported_release(term()) :: :ok | {:error, :source_release_unsupported}
  def check_supported_release(version) do
    if Replicant.supported_server_version?(version),
      do: :ok,
      else: {:error, :source_release_unsupported}
  end
end

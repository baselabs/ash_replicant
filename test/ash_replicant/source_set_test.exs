# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.SourceSetTest do
  @moduledoc """
  The decoder-scoped source table-set admission (ADR-0009 upstream / ADR-0026
  here): ONE home deciding which table-set key the activation census reads,
  using Replicant's own validation and table-set normalization.
  """
  use ExUnit.Case, async: true

  alias AshReplicant.SourceSet
  alias AshReplicant.Test.Marquee.Sink
  alias AshReplicant.Test.Messages
  alias Replicant.Config

  test "an absent decoder defaults to pgoutput with the publication rule" do
    assert {:ok, set} = normalize(publication: "orders_pub")
    assert set.decoder == :pgoutput
    assert set.publication == ["orders_pub"]
    assert set.replication_sets == nil
  end

  test "a publication list normalizes unchanged" do
    assert {:ok, set} = normalize(publication: ["a", "b"])
    assert set.publication == ["a", "b"]
  end

  test "go-forward intent reaches Replicant as a boolean" do
    opts = [sink: Sink, connection: [database: "postgres"], publication: "orders_pub"]

    for {value, expected} <- [{true, true}, {false, false}, {nil, false}, {:disabled, false}] do
      start_opts = Keyword.put(opts, :go_forward_only, value)
      assert :ok = SourceSet.validate_start_options(start_opts)

      transport = SourceSet.transport_options(start_opts, Sink, "source_set_fixture")
      assert Keyword.fetch!(transport, :go_forward_only) == expected
      assert {:ok, %{go_forward_only: ^expected}} = Config.validate(transport)
    end

    transport = SourceSet.transport_options(opts, Sink, "source_set_fixture")
    refute Keyword.has_key?(transport, :go_forward_only)
    assert {:ok, %{go_forward_only: false}} = Config.validate(transport)
  end

  test "Replicant validates the pgoutput transport groups and snapshot modes" do
    sink = Code.ensure_loaded!(Messages.Sink)

    opts = [
      sink: sink,
      connection: [hostname: "127.0.0.1", port: 1, database: "postgres"],
      publication: ["orders_pub", "items_pub"],
      decoder: :pgoutput,
      origin: :none,
      batch_delivery: [max_transactions: 5, max_delay_ms: 25],
      streaming: [max_concurrent_txns: 2, spill: [dir: "spill", max_spill_bytes: 1_024]],
      max_inflight_lag: 512,
      receive_timeout: 5_000,
      max_command_retries: 2,
      failover: true
    ]

    for snapshot <- [false, true, [mode: :incremental, chunk_rows: 50, max_pending_chunks: 2]] do
      start_opts = Keyword.put(opts, :snapshot, snapshot)
      assert :ok = SourceSet.validate_start_options(start_opts)

      transport = SourceSet.transport_options(start_opts, sink, "source_set_fixture")

      for {key, value} <- start_opts do
        assert Keyword.fetch!(transport, key) == value
      end

      assert {:ok, %{slot_name: "source_set_fixture", snapshot: ^snapshot, messages: true}} =
               Config.validate(transport)

      transport =
        start_opts
        |> Keyword.put(:messages, false)
        |> SourceSet.transport_options(sink, "source_set_fixture")

      assert {:ok, %{messages: false}} = Config.validate(transport)
    end
  end

  test "the receive watchdog option reaches Replicant unchanged" do
    for timeout <- [:infinity, 2, 30_000, 4_294_967_295] do
      opts = [
        sink: AshReplicant.Test.Marquee.Sink,
        connection: [database: "postgres"],
        publication: "orders_pub",
        receive_timeout: timeout
      ]

      assert :ok = SourceSet.validate_start_options(opts)

      transport_opts = SourceSet.transport_options(opts, opts[:sink], "source_set_fixture")
      assert Keyword.fetch!(transport_opts, :receive_timeout) == timeout
      assert {:ok, %{receive_timeout: ^timeout}} = Config.validate(transport_opts)
    end
  end

  test "start option validation rejects malformed and out-of-range receive timeouts" do
    for timeout <- [nil, false, :invalid, "30000", 2.0, -1, 0, 1, 4_294_967_296] do
      opts = [sink: AshReplicant.Test.Marquee.Sink, receive_timeout: timeout]
      assert SourceSet.validate_start_options(opts) == {:error, {:invalid, :receive_timeout}}
    end
  end

  test "explicit origin modes validate and reach both the transport and the normalized source" do
    table_sets = [[publication: "orders_pub"], [decoder: :pglogical, replication_sets: "default"]]

    for table_set <- table_sets, origin <- [:any, :none] do
      opts = [sink: Sink, connection: [database: "postgres"], origin: origin] ++ table_set
      assert :ok = SourceSet.validate_start_options(opts)

      transport = SourceSet.transport_options(opts, Sink, "source_set_fixture")
      assert Keyword.fetch!(transport, :origin) == origin
      assert {:ok, %{origin: ^origin}} = Config.validate(transport)
      assert {:ok, %SourceSet{origin: ^origin}} = normalize([origin: origin] ++ table_set)
    end
  end

  test "an omitted origin stays omitted in the transport plan" do
    transport = SourceSet.transport_options([publication: "pub"], Sink, "source_set_fixture")

    refute Keyword.has_key?(transport, :origin)
    assert {:ok, %SourceSet{origin: nil}} = normalize(publication: "orders_pub")
  end

  test "start option validation rejects invalid origin values" do
    for invalid <- [nil, false, "none", :local] do
      assert SourceSet.validate_start_options(sink: Sink, origin: invalid) ==
               {:error, {:invalid, :origin}}
    end
  end

  test "pgoutput without a publication fails with the config atom" do
    assert normalize([]) == {:error, :config_invalid}
    assert normalize(publication: "") == {:error, :config_invalid}
    assert normalize(publication: []) == {:error, :config_invalid}
  end

  test "pglogical requires replication sets" do
    assert {:ok, set} =
             normalize(decoder: :pglogical, replication_sets: "default")

    assert set.decoder == :pglogical
    assert set.replication_sets == ["default"]
    assert set.publication == nil

    assert normalize(decoder: :pglogical) == {:error, :config_invalid}
    assert normalize(decoder: :pglogical, replication_sets: "") == {:error, :config_invalid}

    assert normalize(decoder: :pglogical, replication_sets: []) ==
             {:error, :config_invalid}
  end

  test "an unknown decoder atom fails with the config atom upstream itself uses" do
    assert normalize(decoder: :pg_logical, publication: "p") ==
             {:error, :config_invalid}

    assert normalize(decoder: "pglogical", replication_sets: ["default"]) ==
             {:error, :config_invalid}
  end

  test "the census table-set decision names which member feeds the census" do
    {:ok, pgoutput} = normalize(publication: "p")
    {:ok, pglogical} = normalize(decoder: :pglogical, replication_sets: ["default"])

    assert SourceSet.census_member(pgoutput) == {:publication, ["p"]}
    assert SourceSet.census_member(pglogical) == {:replication_sets, ["default"]}
  end

  test "the table-set keys match the supported decoder rules" do
    assert SourceSet.table_set_keys() == %{pgoutput: :publication, pglogical: :replication_sets}
  end

  test "source release admission matches Replicant at both boundaries" do
    for version <- [149_999, 200_000, "150000", nil] do
      assert {:error, :source_release_unsupported} = SourceSet.check_supported_release(version)
    end

    for version <- [150_000, 199_999] do
      assert :ok = SourceSet.check_supported_release(version)
    end
  end

  defp normalize(opts) do
    SourceSet.normalize(
      Keyword.put(opts, :connection, database: "postgres"),
      AshReplicant.Test.Marquee.Sink,
      "source_set_fixture"
    )
  end

  describe "the pipeline's required-key table derives from the home" do
    # A host pipeline module whose config names each decoder in turn: its
    # required-key validation must demand exactly the key SourceSet maps to
    # that decoder — a re-introduced hand-synced copy in pipeline.ex that
    # diverged (the 1.5.0 shape) reds here.
    defmodule ConfigPipeline do
      @moduledoc false
      use AshReplicant.Pipeline,
        otp_app: :ash_replicant,
        sink: AshReplicant.Test.Marquee.Sink
    end

    @base [
      connection: [hostname: "127.0.0.1", port: 1, database: "postgres"],
      source_identity: [system_identifier: "741852963", database: "postgres"]
    ]

    test "every admitted decoder's own key admits the config; any other decoder's key does not" do
      for {decoder, key} <- SourceSet.table_set_keys() do
        own = Keyword.put(Keyword.put(@base, :decoder, decoder), key, ["x"])

        assert {:ok, admitted} = start_with(own)
        assert admitted[:decoder] == decoder

        transport = SourceSet.transport_options(admitted, Sink, "source_set_fixture")

        assert {:ok, %{decoder: ^decoder}} = Config.validate(transport)
        assert Keyword.fetch!(transport, key) == ["x"]
        refute Keyword.has_key?(transport, :source_identity)

        for {other_decoder, other_key} <- SourceSet.table_set_keys(),
            other_decoder != decoder do
          substituted =
            Keyword.put(Keyword.put(@base, :decoder, decoder), other_key, ["x"])

          assert_raise ArgumentError, ~r/is configured but incomplete/, fn ->
            start_with(substituted)
          end
        end
      end
    end

    test "configured pipelines reject unknown start options without printing values" do
      config = @base ++ [publication: "pub", unexpected: "fixture-pipeline-value"]
      error = assert_raise ArgumentError, fn -> start_with(config) end

      assert Exception.message(error) =~ ":unexpected"
      refute Exception.message(error) =~ "fixture-pipeline-value"
    end

    test "a removed decoder fails configuration validation without showing its value" do
      error =
        assert_raise ArgumentError, fn ->
          start_with(@base ++ [decoder: :wal2json, tables: [{"public", "orders"}]])
        end

      assert Exception.message(error) =~ ":decoder"
      refute Exception.message(error) =~ "wal2json"
    end

    test "removed table options fail configuration validation without showing their values" do
      for key <- [:tables, :allow_keyless_tables, :schema_check_interval] do
        config = Keyword.put(@base ++ [publication: "pub"], key, "private-value")
        error = assert_raise ArgumentError, fn -> start_with(config) end

        assert Exception.message(error) =~ inspect(key)
        refute Exception.message(error) =~ "private-value"
      end
    end

    defp start_with(config) do
      original = Application.get_env(:ash_replicant, ConfigPipeline)
      Application.put_env(:ash_replicant, ConfigPipeline, config)

      try do
        AshReplicant.Pipeline.start_options(
          :ash_replicant,
          ConfigPipeline,
          AshReplicant.Test.Marquee.Sink
        )
      after
        case original do
          nil -> Application.delete_env(:ash_replicant, ConfigPipeline)
          value -> Application.put_env(:ash_replicant, ConfigPipeline, value)
        end
      end
    end
  end
end

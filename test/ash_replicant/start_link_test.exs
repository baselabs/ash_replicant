# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.StartLinkTest do
  use ExUnit.Case, async: false

  # The unreachable-port fixtures (port 1) deliberately let Postgrex fail to
  # connect and RETRY — its protocol-level [error] logs are expected test
  # behavior, not uncontrolled errors, but they match the structural
  # battery's no-error gate. Capture them (shown only on failure).
  @moduletag capture_log: true

  import ExUnit.CaptureLog

  alias Ecto.Adapters.SQL

  alias AshReplicant.Destination.Generation
  alias AshReplicant.Sink.Impl
  alias AshReplicant.Test.DestinationFixtures
  alias AshReplicant.Test.PG

  defmodule DupSink do
    use AshReplicant.Sink,
      repo: AshReplicant.TestRepo,
      domains: [AshReplicant.Test.DuplicateDomain],
      checkpoint_resource: AshReplicant.Test.Checkpoint,
      slot_name: "dup_slot"
  end

  defmodule ValidSink do
    use AshReplicant.Sink,
      repo: AshReplicant.TestRepo,
      domains: [AshReplicant.Test.Domain],
      checkpoint_resource: AshReplicant.Test.Checkpoint,
      slot_name: "valid_slot"
  end

  defmodule LeaseSink do
    use AshReplicant.Sink,
      repo: AshReplicant.TestRepo,
      domains: [AshReplicant.Test.Domain],
      checkpoint_resource: AshReplicant.Test.Checkpoint,
      slot_name: "lease_slot"
  end

  @source_identity [system_identifier: "741852963", database: "postgres"]

  defp start_opts(extra \\ []) do
    Keyword.merge(
      [
        sink: ValidSink,
        connection: [
          hostname: "127.0.0.1",
          port: 1,
          username: "postgres",
          database: "postgres",
          # The unreachable-port fixture rides DBConnection's CoDel queue to
          # its refusal: with the defaults one activation stalls ~6s on the
          # queue-drop delay (queue_target 50 / queue_interval 2000), and the
          # stacked waits blew ExUnit's ceiling on compatibility runners
          # (run 32698769957, twice — cells rotate). Tight queue bounds make
          # the refusal deterministic: measured 6000ms → 152ms per activation.
          # Nothing under test depends on how long the refusal takes, only
          # that the port is unreachable.
          queue_target: 5,
          queue_interval: 50,
          pool_timeout: 250,
          timeout: 250
        ],
        publication: "valid_pub",
        source_identity: @source_identity,
        go_forward_only: true
      ],
      extra
    )
  end

  setup do
    for slot <- ["valid_slot", "lease_slot", "runtime_drift_slot"] do
      AshReplicant.stop_supervised(slot)
      :persistent_term.erase({AshReplicant, slot})
    end

    on_exit(fn ->
      for slot <- ["valid_slot", "lease_slot", "runtime_drift_slot"] do
        AshReplicant.stop_supervised(slot)
        :persistent_term.erase({AshReplicant, slot})
      end

      :persistent_term.erase({LeaseSink, :observer})
    end)

    :ok
  end

  test "a duplicate {schema,table} across the sink's domains fails closed before starting a pipeline" do
    assert {:error, {:duplicate_source, {"public", "dup_orders"}}} =
             AshReplicant.start_link(
               sink: DupSink,
               connection: [
                 hostname: "localhost",
                 port: 5599,
                 username: "postgres",
                 database: "postgres"
               ],
               publication: "dup_pub",
               source_identity: @source_identity
             )

    # fail-closed: no index cached (slot_name is baked in DupSink), no pipeline.
    assert :persistent_term.get({AshReplicant, "dup_slot"}, :none) == :none
  end

  test "the session-identity guard is decoder-shape aware (direct drive)" do
    # ADR-0026: the transport's context names `publication:` as the list for
    # pgoutput and nil for the plugin decoders — the guard compares that view
    # against the admitted source set, failing closed in both cross-shape
    # directions. The plugin ACCEPT side is the live decoder lanes' job.
    identity = %Replicant.SessionIdentity{
      system_identifier: "741852963",
      timeline_id: 1,
      current_lsn: 0,
      database: "postgres"
    }

    pgoutput_set = %AshReplicant.SourceSet{decoder: :pgoutput, publication: ["valid_pub"]}

    pglogical_set = %AshReplicant.SourceSet{
      decoder: :pglogical,
      replication_sets: ["default"]
    }

    config = fn set ->
      %{
        slot_name: "valid_slot",
        source_set: set,
        source_identity: %{system_identifier: "741852963", database: "postgres"},
        checkpoint_resource: AshReplicant.Test.Checkpoint,
        source_contract: %{}
      }
    end

    # Cross-shape both directions: fail closed BEFORE any bind work.
    assert {:error, :source_identity_mismatch} =
             Impl.handle_session_identity(
               config.(pglogical_set),
               identity,
               %{slot_name: "valid_slot", publication: ["valid_pub"]}
             )

    assert {:error, :source_identity_mismatch} =
             Impl.handle_session_identity(
               config.(pgoutput_set),
               identity,
               %{slot_name: "valid_slot", publication: nil}
             )

    # The plugin ACCEPT side passes the guard (and dies in the bind body on
    # the contract-less config, scrubbed — the scrub_boundary pattern).
    assert {:error, %AshReplicant.Error{reason: :sink_failed}} =
             Impl.handle_session_identity(
               config.(pglogical_set),
               identity,
               %{slot_name: "valid_slot", publication: nil}
             )
  end

  test "an invalid origin is refused before source identity validation" do
    assert {:error, :config_invalid} = AshReplicant.start_link(sink: ValidSink, origin: "none")
    assert :persistent_term.get({AshReplicant, "valid_slot"}, :none) == :none
  end

  test "a rejected Replicant configuration leaves no resolver generation cached" do
    result =
      AshReplicant.start_link(
        sink: ValidSink,
        connection: [
          hostname: "localhost",
          port: 5599,
          username: "postgres",
          database: "postgres"
        ],
        publication: "invalid publication with spaces!",
        source_identity: @source_identity
      )

    assert result == {:error, :invalid_identifier}
    assert :persistent_term.get({AshReplicant, "valid_slot"}, :none) == :none
  end

  # Load-budget class (see the accepted-path note below): every port-1
  # activation walks the ~56-module code fingerprint through the SERIALIZED
  # Erlang code server, so full-core scheduler starvation stretches an
  # activation from ~150ms to seconds (measured: the transport-options
  # loop of eight walks blew the 60s default under local 10-core
  # saturation; CI's 4-core runners starve harder). The ceilings bound
  # WAITING ONLY — the start-gate outcome under test is scheduler-
  # independent. 180s across every activation-bearing test.
  @tag timeout: 180_000
  test "a concurrent duplicate start cannot replace or erase the winner generation" do
    capture_log(fn ->
      [first, second] =
        for _ <- 1..2 do
          Task.async(fn -> AshReplicant.start_link(start_opts()) end)
        end

      # Two full activation chains against the deliberately-unreachable port
      # can exceed any fixed await under battery load — this test flaked at
      # the 5s default (2026-08-15) and once more at 15s under the no-DB
      # battery; the race under test is the START GATE (the return-value
      # asserts below fire the moment both tasks return), so the ceiling only
      # bounds waiting, never the outcome. 60s.
      results = [Task.await(first, 60_000), Task.await(second, 60_000)]

      assert [{:ok, winner}] = Enum.filter(results, &match?({:ok, _pid}, &1))
      assert [duplicate] = Enum.reject(results, &match?({:ok, _pid}, &1))
      assert duplicate == {:error, :slot_already_active}
      assert Process.alive?(winner)

      generation = :persistent_term.get({AshReplicant, "valid_slot"}, :none)

      assert %Generation{
               reference: generation_ref,
               sink: ValidSink,
               sink_config: sink_config,
               sink_config_digest: config_digest,
               resolver_index: index,
               manifest_digest: manifest_digest,
               code_modules: code_modules,
               code_fingerprint: code_fingerprint,
               dynamic_repo: AshReplicant.TestRepo
             } = generation

      assert is_reference(generation_ref)
      assert sink_config == ValidSink.__ash_replicant_config__()
      assert byte_size(config_digest) == 32
      assert byte_size(manifest_digest) == 32
      assert ValidSink in code_modules
      assert byte_size(code_fingerprint) == 32
      assert map_size(index) >= 1

      Process.sleep(25)
      assert :persistent_term.get({AshReplicant, "valid_slot"}) == generation
      assert :ok = AshReplicant.stop_supervised("valid_slot")
    end)
  end

  describe "checkpoint operator functions (validation + lease refusals)" do
    test "adopt_checkpoint validates its arguments value-free" do
      identity = [system_identifier: "741852963", database: "postgres"]

      for bad <- [-1, "x", 1.5] do
        assert {:error, %AshReplicant.Error{reason: :checkpoint_adopt_invalid}} =
                 AshReplicant.adopt_checkpoint(ValidSink, identity, bad)
      end

      for bad_identity <- [
            nil,
            [],
            [system_identifier: "", database: "postgres"],
            [system_identifier: "1"]
          ] do
        assert {:error, _} = AshReplicant.adopt_checkpoint(ValidSink, bad_identity, 5)
      end

      assert {:error, %AshReplicant.Error{reason: :checkpoint_adopt_invalid}} =
               AshReplicant.adopt_checkpoint(:not_a_sink, identity, 5)
    end

    test "acknowledge_checkpoint_timeline validates the timeline value" do
      identity = [system_identifier: "741852963", database: "postgres"]

      for bad <- [-1, "x", nil] do
        assert {:error, %AshReplicant.Error{reason: :checkpoint_adopt_invalid}} =
                 AshReplicant.acknowledge_checkpoint_timeline(ValidSink, identity, bad)
      end
    end

    @tag timeout: 180_000
    test "operator functions refuse a live slot (offline-only)" do
      identity = [system_identifier: "741852963", database: "postgres"]

      capture_log(fn ->
        assert {:ok, _pid} = AshReplicant.start_link(start_opts())

        assert {:error, %AshReplicant.Error{op: :slot_already_active}} =
                 AshReplicant.adopt_checkpoint(ValidSink, identity, 5)

        assert {:error, %AshReplicant.Error{op: :slot_already_active}} =
                 AshReplicant.reset_checkpoint(ValidSink, identity)

        assert {:error, %AshReplicant.Error{op: :slot_already_active}} =
                 AshReplicant.acknowledge_checkpoint_timeline(ValidSink, identity, 1)

        assert :ok = AshReplicant.stop_supervised("valid_slot")
      end)
    end
  end

  # The validation half of the identity contract: pure option validation,
  # no connection. Split from the accepted-path half (below) so a runner
  # failure names its half — this test has lottery-ed across three runs on
  # three different cells and the receipt was the only surviving evidence.
  test "source identity is required (option validation, value-free)" do
    assert {:error, :source_identity_required} =
             AshReplicant.start_link(Keyword.delete(start_opts(), :source_identity))

    for identity <- [
          nil,
          [],
          [system_identifier: "", database: "postgres"],
          [system_identifier: "1"]
        ] do
      assert {:error, :source_identity_required} =
               AshReplicant.start_link(start_opts(source_identity: identity))
    end
  end

  # Activation deliberately targets an unreachable port; the
  # queue bounds on the fixture make the refusal deterministic (~150ms
  # measured; the CoDel defaults made one activation stall ~6s and blew
  # ExUnit's ceiling on compatibility runners). The fingerprint walk
  # rides the serialized code server, so a saturated runner (4-core CI
  # under the full battery) can consume the 120s this test once carried
  # (run 35689545248, latest-compatible cell, starved stop path); the
  # ceiling bounds waiting only, never the outcome. 180s.
  @tag timeout: 180_000
  # Mechanism-named ceiling (not a widened window): this test runs two
  # activation+stop cycles against the unreachable-port fixture, and each
  # cycle stacks bounded-but-real waits (the preflight connection's query
  # refusal and pool shutdown, the resume probe's, the pipeline teardown).
  # ExUnit's 60s DEFAULT ceiling sits AT the test's own internal budget —
  # the Task.await below allows 60s alone — so compatibility-runner
  # starvation accumulates past the ceiling with no behavior defect (CI
  # 37076602983, latest-compatible cell; the same stacked-wait class as run
  # 32698769957 the queue-bounds fix below already named). 180s is this
  # file's own slow-test precedent (the override test below); a WEDGED stop
  # is still caught by the 60s stop await below with its named flunk.
  @tag timeout: 180_000
  test "the accepted path starts, the guard compares without returning values, and it stops" do
    log =
      capture_log(fn ->
        assert {:ok, _pid} = AshReplicant.start_link(start_opts())
        assert function_exported?(ValidSink, :handle_session_identity, 2)

        context = %{slot_name: "valid_slot", publication: ["valid_pub"]}

        # The accepted path now BINDS the checkpoint row (B2) — without a live
        # DB it fails closed into a value-free error; the accepted-path :ok
        # proof lives in the integration marquees (checkpoint_binding_test).
        assert match?(
                 {:error, %AshReplicant.Error{}},
                 ValidSink.handle_session_identity(
                   %Replicant.SessionIdentity{
                     system_identifier: "741852963",
                     timeline_id: 1,
                     current_lsn: 0,
                     database: "postgres"
                   },
                   context
                 )
               )

        assert {:error, :source_identity_mismatch} =
                 ValidSink.handle_session_identity(
                   %Replicant.SessionIdentity{
                     system_identifier: "sentinel-system-value",
                     timeline_id: 1,
                     current_lsn: 0,
                     database: "sentinel-database-value"
                   },
                   context
                 )

        for {identity, mismatched_context} <- [
              {%Replicant.SessionIdentity{
                 system_identifier: "sentinel-system-value",
                 timeline_id: 1,
                 current_lsn: 0,
                 database: "postgres"
               }, context},
              {%Replicant.SessionIdentity{
                 system_identifier: "741852963",
                 timeline_id: 1,
                 current_lsn: 0,
                 database: "sentinel-database-value"
               }, context},
              {%Replicant.SessionIdentity{
                 system_identifier: "741852963",
                 timeline_id: 1,
                 current_lsn: 0,
                 database: "postgres"
               }, %{context | slot_name: "wrong-slot"}},
              {%Replicant.SessionIdentity{
                 system_identifier: "741852963",
                 timeline_id: 1,
                 current_lsn: 0,
                 database: "postgres"
               }, %{context | publication: ["wrong-publication"]}}
            ] do
          assert {:error, :source_identity_mismatch} =
                   ValidSink.handle_session_identity(identity, mismatched_context)
        end

        # A stop that never completes is a WEDGED transport — name it
        # structurally instead of letting it eat the test's ceiling. The
        # task is UNLINKED (the monitor stays): Task.async's LINK would
        # kill the test on any abnormal stop exit — an exit carries no
        # stacktrace, so the battery receipt could only ever say
        # "(no repo frame)" (four CI occurrences, runs 37076602983 and
        # 37099288841 among them, none able to name the cause). Unlinked,
        # the receive below FLUNKS on the stop's actual exit reason (the
        # reason reaches the preserved local output; the formatter sites
        # the flunk by file:line on CI), on an unexpected return value, or
        # on the 60s wedge — each an assert-failure the formatter can
        # attribute.
        stopper = Task.async(fn -> AshReplicant.stop_supervised("valid_slot") end)
        Process.unlink(stopper.pid)
        ref = stopper.ref

        receive do
          {^ref, :ok} -> :ok
          {^ref, other} -> flunk("stop_supervised returned #{inspect(other)}")
          {:DOWN, ^ref, :process, _pid, reason} -> flunk("stop task died: #{inspect(reason)}")
        after
          60_000 -> flunk("stop_supervised never returned against the unreachable transport")
        end

        assert :none == :persistent_term.get({AshReplicant, "valid_slot"}, :none)
      end)

    refute log =~ "sentinel-system-value"
    refute log =~ "sentinel-database-value"
  end

  @tag timeout: 180_000
  test "the generated identity guard cannot be overridden by a host sink" do
    log =
      capture_log(fn ->
        [{sink, _bytecode}] =
          Code.compile_string("""
          defmodule AshReplicant.Test.OverrideIdentitySink do
            use AshReplicant.Sink,
              repo: AshReplicant.TestRepo,
              domains: [AshReplicant.Test.Domain],
              checkpoint_resource: AshReplicant.Test.Checkpoint,
              slot_name: "override_identity_slot"

            @identity_overridable Module.overridable?(__MODULE__, {:handle_session_identity, 2})
            def identity_overridable?, do: @identity_overridable
          end
          """)

        refute sink.identity_overridable?()

        assert {:ok, _pid} = AshReplicant.start_link(start_opts(sink: sink))

        assert {:error, :source_identity_mismatch} =
                 sink.handle_session_identity(
                   %Replicant.SessionIdentity{
                     system_identifier: "wrong",
                     database: "wrong",
                     timeline_id: 1,
                     current_lsn: 0
                   },
                   %{slot_name: "override_identity_slot", publication: ["valid_pub"]}
                 )

        assert :ok = AshReplicant.stop_supervised("override_identity_slot")
      end)

    refute log =~ "wrong"
  end

  test "missing sink fails structurally without exposing connection options" do
    sentinel = "sentinel-connection-password"

    log =
      capture_log(fn ->
        assert {:error, :sink_required} =
                 AshReplicant.start_link(
                   connection: [password: sentinel],
                   publication: "valid_pub",
                   source_identity: @source_identity
                 )
      end)

    refute log =~ sentinel
  end

  @tag timeout: 180_000
  test "generation cleanup only erases the generation that lost activation" do
    key = {AshReplicant, "valid_slot"}
    loser = make_ref()

    # The pipeline stays alive throughout (the owner erases the generation
    # if it dies), so the whole flow lives inside one log window.
    capture_log(fn ->
      assert {:ok, _owner} = AshReplicant.start_link(start_opts())

      assert %Generation{reference: winner} = runtime = :persistent_term.get(key)

      assert :ok = AshReplicant.erase_generation("valid_slot", loser)
      assert runtime == :persistent_term.get(key)
      assert :ok = AshReplicant.erase_generation("valid_slot", winner)
      assert :none == :persistent_term.get(key, :none)

      assert :ok = AshReplicant.stop_supervised("valid_slot")
    end)
  end

  # One activation per test: each start_link walks the full code
  # fingerprint through the serialized Erlang code server, and a starved
  # runner stretched the old six-case loop past every ceiling (measured
  # past 180s under full-core saturation). Splitting bounds the blast to
  # one option and names the starved case — the same split the identity
  # contract took for the same reason.
  test "unknown start options fail before a pipeline can be admitted" do
    assert {:error, :config_invalid} =
             AshReplicant.start_link(start_opts(misspelled_start_option: "fixture-start-value"))

    assert :persistent_term.get({AshReplicant, "valid_slot"}, :none) == :none
  end

  @transport_option_cases [
    streaming: :invalid,
    max_inflight_lag: -1,
    max_command_retries: -1,
    failover: :invalid,
    # C1: :messages is now an ADAPTER-recognized forwarded option (a
    # message-capable sink gets `messages: true` by default) — a bad
    # value must reach Replicant's config gate and fail closed.
    messages: :invalid,
    # C2: :batch_delivery is forwarded to Replicant (the generated
    # sink implements handle_batch/1 unconditionally) — a bad shape
    # must reach Replicant's normalize_batch gate and fail closed,
    # never start silently unbatched.
    batch_delivery: :invalid
  ]

  for {key, bad_value} <- @transport_option_cases do
    @tag timeout: 180_000
    test "transport-only option #{inspect(key)} is forwarded instead of silently discarded" do
      assert {:error, :config_invalid} =
               AshReplicant.start_link(start_opts([{unquote(key), unquote(bad_value)}]))

      assert :persistent_term.get({AshReplicant, "valid_slot"}, :none) == :none
    end
  end

  @tag timeout: 180_000
  test "valid transport-only options start and stop cleanly" do
    capture_log(fn ->
      assert {:ok, _pid} =
               AshReplicant.start_link(
                 start_opts(
                   streaming: [max_concurrent_txns: 2],
                   max_inflight_lag: 1_024,
                   max_command_retries: 2,
                   failover: false
                 )
               )

      assert :ok = AshReplicant.stop_supervised("valid_slot")
    end)
  end

  test "incremental snapshot rejects a sink without complete provenance coverage" do
    opts =
      start_opts(
        go_forward_only: false,
        snapshot: [mode: :incremental, chunk_rows: 10, max_pending_chunks: 2]
      )

    assert {:error, :snapshot_unsupported} = AshReplicant.start_link(opts)
    assert :persistent_term.get({AshReplicant, "valid_slot"}, :none) == :none

    # C2: handle_batch/1 is generated unconditionally (batch semantics need
    # nothing beyond the admitted generation; batch_delivery stays a
    # pipeline-level knob), so the sink satisfies Replicant's
    # supports_batch?/1 start gate for ANY caller that opts in.
    assert function_exported?(ValidSink, :handle_batch, 1)
    refute function_exported?(ValidSink, :handle_message, 2)
    assert function_exported?(ValidSink, :snapshot_progress, 0)
    assert Replicant.Sink.supports_incremental_snapshot?(ValidSink)
  end

  test "a foreign effective dynamic Repo is rejected before activation state" do
    previous = AshReplicant.TestRepo.put_dynamic_repo(DestinationFixtures.ForeignRepo)

    try do
      assert {:error, {:invalid_destination_config, :effective_repo}} =
               AshReplicant.start_link(start_opts())

      assert :none == :persistent_term.get({AshReplicant, "valid_slot"}, :none)
    after
      AshReplicant.TestRepo.put_dynamic_repo(previous)
    end
  end

  @tag timeout: 180_000
  test "a foreign effective dynamic Repo is rejected at callback entry" do
    # One window covers the live pipeline (the retrying port-1 connection)
    # through the stop — with the generation ALIVE, so the callback error
    # below is the foreign-repo rejection itself, not a missing generation.
    capture_log(fn ->
      assert {:ok, _owner} = AshReplicant.start_link(start_opts())

      task =
        Task.async(fn ->
          previous =
            AshReplicant.TestRepo.put_dynamic_repo(DestinationFixtures.ForeignRepo)

          try do
            ValidSink.checkpoint()
          after
            AshReplicant.TestRepo.put_dynamic_repo(previous)
          end
        end)

      assert {:error, %AshReplicant.Error{reason: :config_invalid, op: :callback}} =
               Task.await(task, 15_000)

      assert :ok = AshReplicant.stop_supervised("valid_slot")
    end)
  end

  @tag timeout: 180_000
  test "stop waits for a mutating callback to leave the destination lease" do
    observer = self()

    # One window: the pipeline stays live through the callback (the owner
    # erases the generation if it dies), so the lease is genuinely held
    # against the stopper, and the retrying port-1 connection never logs
    # past the window.
    capture_log(fn ->
      assert {:ok, _owner} = AshReplicant.start_link(start_opts(sink: LeaseSink))

      callback =
        Task.async(fn ->
          result =
            AshReplicant.run_callback("lease_slot", LeaseSink, fn config ->
              send(observer, {:inside_callback, self(), config.dynamic_repo})

              receive do
                :release_callback -> {:ok, 777}
              end
            end)

          {result, AshReplicant.TestRepo.get_dynamic_repo()}
        end)

      # Callback entry re-validates the admitted generation: a manifest walk plus
      # a bytecode fingerprint of the ~56-module closure (file reads through the
      # serialized code server). ~4ms warm; observed >1s once under battery IO
      # load (coincident with a substrate checkpoint), so budget for load — the
      # assert still proves entry + dynamic repo, which is its actual subject.
      assert_receive {:inside_callback, callback_pid, AshReplicant.TestRepo}, 15_000

      stopper = Task.async(fn -> AshReplicant.stop_supervised("lease_slot") end)
      # Negative window: the lease is HELD, so the stopper must not finish. Load
      # only makes a held lease more likely to still be held — keep it tight.
      assert Task.yield(stopper, 50) == nil

      send(callback_pid, :release_callback)
      assert {{:ok, 777}, AshReplicant.TestRepo} = Task.await(callback, :infinity)
      assert :ok = Task.await(stopper, :infinity)
      assert :none == :persistent_term.get({AshReplicant, "lease_slot"}, :none)
    end)
  end

  # Cross-vendor REL02 (claude peer): the durable :operator_stopped tombstone
  # is written AFTER safe_stop — the census halt path's D3 ordering. An
  # admitted checkpoint write that commits while the stopper waits on the
  # lease CLEARS the durable terminal columns; recording the stop before the
  # pipeline is down lets that late clear erase the stop's own record (the
  # node-local leg stays right; the durable evidence died with the restart).
  @tag :integration
  test "an advance committing during a stop cannot erase the durable stop tombstone" do
    PG.auto_sandbox!()
    checkpoint = AshReplicant.Test.Checkpoint
    observer = self()

    cleanup = fn ->
      SQL.query!(
        AshReplicant.TestRepo,
        "DELETE FROM ash_replicant_checkpoints WHERE slot_name = $1",
        ["lease_slot"]
      )

      :persistent_term.erase({AshReplicant.Status, "lease_slot"})
    end

    on_exit(cleanup)

    # lease_slot's checkpoint row: pre-seeded with a terminal record (a prior
    # generation's halt), so the callback's advance-shaped clear has
    # something a real delivery would clear.
    seed_row = fn ->
      AshReplicant.Test.Checkpoint
      |> Ash.create!(
        %{
          source_system_id: "741852963",
          source_database: "postgres",
          slot_name: "lease_slot",
          commit_lsn: 100,
          terminal_cause: "sink_failed",
          terminal_class: "halt"
        },
        action: :upsert,
        upsert?: true,
        upsert_identity: :source_slot,
        authorize?: false
      )
    end

    seed_row.()

    capture_log(fn ->
      assert {:ok, _owner} = AshReplicant.start_link(start_opts(sink: LeaseSink))

      callback =
        Task.async(fn ->
          AshReplicant.run_callback("lease_slot", LeaseSink, fn _config ->
            send(observer, {:inside_stop_window, self()})

            receive do
              :do_advance ->
                # The advance-shaped checkpoint write: exactly what
                # clear_terminal_tombstone!/1 emits on a committed delivery
                # over a row carrying a terminal record.
                checkpoint
                |> Ash.create!(
                  %{
                    source_system_id: "741852963",
                    source_database: "postgres",
                    slot_name: "lease_slot",
                    terminal_cause: nil,
                    terminal_class: nil,
                    terminal_at: nil
                  },
                  action: :upsert,
                  upsert?: true,
                  upsert_identity: :source_slot,
                  upsert_fields: [:terminal_cause, :terminal_class, :terminal_at],
                  authorize?: false
                )

                send(observer, :advanced)

                receive do
                  :release_callback -> {:ok, 777}
                end
            end
          end)
        end)

      assert_receive {:inside_stop_window, callback_pid}, 15_000

      stopper = Task.async(fn -> AshReplicant.stop_supervised("lease_slot") end)
      assert Task.yield(stopper, 50) == nil

      # The advance commits INSIDE the stop window (the lease is held).
      send(callback_pid, :do_advance)
      assert_receive :advanced, 15_000
      send(callback_pid, :release_callback)
      assert {:ok, 777} = Task.await(callback, :infinity)
      assert :ok = Task.await(stopper, :infinity)

      # The durable leg records the STOP — the late advance's terminal-clear
      # landed BEFORE the stop's record, not after it.
      {:ok, [[cause]]} =
        SQL.query!(
          AshReplicant.TestRepo,
          "SELECT terminal_cause FROM ash_replicant_checkpoints WHERE slot_name = $1",
          ["lease_slot"]
        )
        |> then(&{:ok, &1.rows})

      assert cause == "operator_stopped"
    end)
  end

  @tag timeout: 180_000
  test "a hot-loaded sink config is never merged into the admitted generation" do
    module = AshReplicant.Test.RuntimeDriftSink
    previous_ignore = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)

    try do
      compile_runtime_sink(module, [AshReplicant.Test.Domain])

      # One window: the pipeline stays live (the owner erases the
      # generation if it dies), so the drift assert below exercises the
      # LIVE admitted generation, and the port-1 retry noise never logs
      # past the window.
      capture_log(fn ->
        assert {:ok, _owner} = AshReplicant.start_link(start_opts(sink: module))

        compile_runtime_sink(module, [DestinationFixtures.NamedDefaultDomain])

        handle_schema_change = Function.capture(module, :handle_schema_change, 2)

        assert {:error, %AshReplicant.Error{reason: :config_invalid}} =
                 handle_schema_change.(
                   %Replicant.SchemaChange{
                     kind: :additive,
                     change: :column_added,
                     schema: "public",
                     table: "orders",
                     detail: "structural"
                   },
                   %{}
                 )

        assert %Generation{sink_config: admitted_config} =
                 :persistent_term.get({AshReplicant, "runtime_drift_slot"})

        assert admitted_config.domains == [AshReplicant.Test.Domain]

        sink_config = Function.capture(module, :__ash_replicant_config__, 0)

        assert sink_config.().domains == [
                 DestinationFixtures.NamedDefaultDomain
               ]

        assert :ok = AshReplicant.stop_supervised("runtime_drift_slot")
      end)
    after
      Code.put_compiler_option(:ignore_module_conflict, previous_ignore)
      :persistent_term.erase({AshReplicant, "runtime_drift_slot"})
      :code.purge(module)
      :code.delete(module)
    end
  end

  @tag timeout: 180_000
  test "hot-loaded code with unchanged sink config is rejected by the fingerprint" do
    module = AshReplicant.Test.RuntimeDriftSink
    previous_ignore = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)

    try do
      compile_runtime_sink(module, [AshReplicant.Test.Domain], :first)

      # One window, pipeline live through the fingerprint-drift assert (same
      # shape as the config-drift test above).
      capture_log(fn ->
        assert {:ok, _owner} = AshReplicant.start_link(start_opts(sink: module))

        compile_runtime_sink(module, [AshReplicant.Test.Domain], :second)
        handle_schema_change = Function.capture(module, :handle_schema_change, 2)

        assert {:error, %AshReplicant.Error{reason: :config_invalid}} =
                 handle_schema_change.(
                   %Replicant.SchemaChange{
                     kind: :additive,
                     change: :column_added,
                     schema: "public",
                     table: "orders",
                     detail: "structural"
                   },
                   %{}
                 )

        assert :ok = AshReplicant.stop_supervised("runtime_drift_slot")
      end)
    after
      Code.put_compiler_option(:ignore_module_conflict, previous_ignore)
      :persistent_term.erase({AshReplicant, "runtime_drift_slot"})
      :code.purge(module)
      :code.delete(module)
    end
  end

  test "all generated public callbacks are final and no effect override hook exists" do
    [{sink, _bytecode}] =
      Code.compile_string("""
      defmodule AshReplicant.Test.FinalCallbacksSink do
        use AshReplicant.Sink,
          repo: AshReplicant.TestRepo,
          domains: [AshReplicant.Test.Domain],
          checkpoint_resource: AshReplicant.Test.Checkpoint,
          slot_name: "final_callbacks_slot"

        @callback_overrides for callback <- #{inspect(final_callbacks())},
                               into: %{},
                               do: {callback, Module.overridable?(__MODULE__, callback)}
        @effect_hook_defined Module.defines?(__MODULE__, {:__ash_replicant_effect__, 3})

        def callback_overrides, do: @callback_overrides
        def effect_hook_defined?, do: @effect_hook_defined
      end
      """)

    assert Enum.all?(sink.callback_overrides(), fn {_callback, overridable?} ->
             not overridable?
           end)

    refute sink.effect_hook_defined?()
  end

  test "attempting to redefine any generated callback fails compilation" do
    assert callback_definitions() |> Map.keys() |> Enum.sort() ==
             final_callbacks() |> Enum.map(fn {name, arity} -> {name, arity} end) |> Enum.sort(),
           "every final callback needs a redefinition fixture"

    for {{name, arity}, definition} <- callback_definitions() do
      module = Module.concat(AshReplicant.Test, "Final#{name}#{arity}Sink")

      assert_raise CompileError, ~r/AshReplicant sink callback #{name}\/#{arity} is final/, fn ->
        Code.compile_string("""
        defmodule #{inspect(module)} do
          use AshReplicant.Sink,
            repo: AshReplicant.TestRepo,
            domains: [AshReplicant.Test.Domain],
            checkpoint_resource: AshReplicant.Test.Checkpoint,
            slot_name: "final_#{name}_#{arity}_slot"

          #{definition}
        end
        """)
      end
    end
  end

  defp final_callbacks do
    [
      handle_session_identity: 2,
      checkpoint: 0,
      handle_transaction: 1,
      sink_kind: 0,
      handle_schema_change: 2,
      handle_snapshot: 2,
      handle_snapshot_complete: 1,
      snapshot_progress: 0
    ]
  end

  defp callback_definitions do
    %{
      {:handle_session_identity, 2} =>
        "def handle_session_identity(_identity, _context), do: :ok",
      {:checkpoint, 0} => "def checkpoint, do: {:ok, nil}",
      {:handle_transaction, 1} => "def handle_transaction(_transaction), do: {:ok, 0}",
      {:sink_kind, 0} => "def sink_kind, do: :append_log",
      {:handle_schema_change, 2} => "def handle_schema_change(_change, _context), do: :ok",
      {:handle_snapshot, 2} => "def handle_snapshot(_changes, _context), do: :ok",
      {:handle_snapshot_complete, 1} => "def handle_snapshot_complete(lsn), do: {:ok, lsn}",
      {:snapshot_progress, 0} => "def snapshot_progress, do: {:ok, nil}"
    }
  end

  defp compile_runtime_sink(module, domains, marker \\ :stable) do
    Code.compile_string("""
    defmodule #{inspect(module)} do
      use AshReplicant.Sink,
        repo: AshReplicant.TestRepo,
        domains: #{inspect(domains)},
        checkpoint_resource: AshReplicant.Test.Checkpoint,
        slot_name: "runtime_drift_slot"

      def runtime_marker, do: #{inspect(marker)}
    end
    """)
  end
end

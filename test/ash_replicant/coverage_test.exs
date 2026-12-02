# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.CoverageTest do
  @moduledoc """
  Pure unit tests for the strict source-coverage rule evaluation and the
  delivery-side accounting guards (roadmap B3) — hand-built census fixtures,
  no database. Every rule's violating fixture asserts the specific value-free
  reason; the closeout mutation proof flips one verdict to redden the matrix.
  """
  use ExUnit.Case, async: true

  alias AshReplicant.{Coverage, Error, SourceSet}

  @table {"public", "orders"}
  @other {"public", "other"}

  defp census(overrides \\ []) do
    base = %{
      @table => %{
        columns: [
          %{name: "id", type: "text"},
          %{name: "note", type: "text"},
          %{name: "external_code", type: "text"},
          %{name: "audit_note", type: "text"}
        ],
        relreplident: "d",
        pk: ["id"]
      }
    }

    Enum.into(overrides, base)
  end

  defp facts(overrides \\ []) do
    base = %{
      @table => %{
        resource: AshReplicant.Test.Order,
        mapped: MapSet.new(["id", "note", "external_code"]),
        skips: MapSet.new(["audit_note"]),
        target_types: %{"id" => :string, "note" => :string, "external_code" => :string},
        tenant?: false,
        append?: false,
        scd2?: false,
        business_key: []
      }
    }

    Enum.into(overrides, base)
  end

  test "the census admission gate refuses unsupported releases as configuration errors" do
    for version <- [149_999, 200_000] do
      assert {:error, %Error{reason: :source_release_unsupported}} =
               Coverage.supported_release_gate(version, %SourceSet{})
    end

    for version <- [150_000, 199_999] do
      assert :ok = Coverage.supported_release_gate(version, %SourceSet{})
    end
  end

  test "the census release gate refuses only pgoutput's local-only filter on PostgreSQL 15" do
    local_pgoutput = %SourceSet{decoder: :pgoutput, origin: :none}

    for release <- [150_000, 159_999] do
      assert {:error, %Error{reason: :origin_unsupported, shape: nil}} =
               Coverage.supported_release_gate(release, local_pgoutput)
    end

    assert :ok = Coverage.supported_release_gate(160_000, local_pgoutput)
    assert :ok = Coverage.supported_release_gate(150_000, %SourceSet{origin: :any})

    local_pglogical = %SourceSet{decoder: :pglogical, origin: :none}
    assert :ok = Coverage.supported_release_gate(150_000, local_pglogical)
  end

  describe "census connection admission — a database-less opts list never starts a pool" do
    import ExUnit.CaptureLog

    # Postgrex.start_link/1 admits an unresolvable :database only INSIDE the
    # pool's connect callback (async): the pool starts "healthy", every retry
    # logs [error], and the census query burns the checkout queue-timeout
    # before faulting. The admission gate must treat a postgrex-UNRESOLVABLE
    # database as the unreachable class BEFORE any pool exists — the same
    # deferred verdict, no wall-clock burn, no uncontrolled [error] output
    # (the structural battery greps exactly that).
    #
    # Resolution must mirror postgrex's own (Utils.default_opts/1 — the SAME
    # resolution the replication stream applies): an absent :database key
    # falls back to PGDATABASE; an explicit nil is stripped, never rescued.
    # The scrubbed env pins the absent-key legs on every host.
    setup do
      old = System.get_env("PGDATABASE")
      System.delete_env("PGDATABASE")

      on_exit(fn ->
        if old, do: System.put_env("PGDATABASE", old), else: System.delete_env("PGDATABASE")
      end)

      :ok
    end

    @identity %{system_identifier: "741852963", database: "ash_replicant_test"}

    defp pgoutput_set(publication),
      do: %AshReplicant.SourceSet{decoder: :pgoutput, publication: publication}

    test "preflight: opts without :database defer immediately and silently" do
      log =
        capture_log(fn ->
          assert {:ok, :deferred} =
                   Coverage.preflight([], @identity, pgoutput_set(["pub"]), %{}, %{}, %{})
        end)

      refute log =~ "[error]", "the census must not log against a pool that can never connect"
    end

    test "preflight: a nil opts list (host omitted :connection) defers the same way" do
      log =
        capture_log(fn ->
          assert {:ok, :deferred} =
                   Coverage.preflight(nil, @identity, pgoutput_set(["pub"]), %{}, %{}, %{})
        end)

      refute log =~ "[error]", "the census must not log against a pool that can never connect"
    end

    test "preflight: an explicit database: nil is stripped by postgrex — unreachable class, no pool" do
      log =
        capture_log(fn ->
          assert {:ok, :deferred} =
                   Coverage.preflight(
                     [hostname: "127.0.0.1", port: 1, database: nil],
                     @identity,
                     pgoutput_set(["pub"]),
                     %{},
                     %{},
                     %{}
                   )
        end)

      refute log =~ "[error]",
             "a nil database is unresolvable (postgrex strips it) — no doomed pool"
    end

    test "reconnect_check: opts without :database return :ok immediately and silently" do
      log =
        capture_log(fn ->
          assert :ok = Coverage.reconnect_check([], @identity, pgoutput_set(["pub"]), %{}, %{})
        end)

      refute log =~ "[error]", "the census must not log against a pool that can never connect"
    end
  end

  describe "evaluate/3 — the rule matrix" do
    test "a fully covered topology is :ok" do
      assert :ok = Coverage.evaluate(census(), facts(), [])
    end

    test "rule 2: a mapped table absent from the publication halts :source_table_missing" do
      assert {:error, %AshReplicant.Error{reason: :source_table_missing, shape: "public.other"}} =
               Coverage.evaluate(census(), facts([other_fact()]), [])
    end

    test "rule 3: an unignored publication table halts :source_table_unmapped" do
      assert {:error, %AshReplicant.Error{reason: :source_table_unmapped, shape: "public.extra"}} =
               Coverage.evaluate(census_with_extra(), facts(), [])
    end

    test "rule 3: an IGNORED publication table passes" do
      assert :ok =
               Coverage.evaluate(census_with_extra(), facts(), [
                 %{schema: "public", table: "extra"}
               ])
    end

    test "rule 4b: an ignore colliding with a mapped relation halts" do
      assert {:error,
              %AshReplicant.Error{
                reason: :config_invalid,
                shape: "ignore_collides_with_mapping=public.orders"
              }} =
               Coverage.evaluate(census(), facts(), [%{schema: "public", table: "orders"}])
    end

    test "rule 5: an unmapped live column halts :source_column_unmapped (names only)" do
      census =
        put_in(census(), [@table, :columns], [
          %{name: "id", type: "text"},
          %{name: "note", type: "text"},
          %{name: "external_code", type: "text"},
          %{name: "audit_note", type: "text"},
          %{name: "surprise", type: "text"}
        ])

      assert {:error,
              %AshReplicant.Error{
                reason: :source_column_unmapped,
                shape: "public.orders(surprise)"
              }} =
               Coverage.evaluate(census, facts(), [])
    end

    test "rule 6: a declared mapped column absent live halts :source_column_missing" do
      census =
        put_in(census(), [@table, :columns], [
          %{name: "id", type: "text"},
          %{name: "note", type: "text"},
          %{name: "audit_note", type: "text"}
        ])

      assert {:error,
              %AshReplicant.Error{
                reason: :source_column_missing,
                shape: "public.orders(external_code)"
              }} =
               Coverage.evaluate(census, facts(), [])
    end

    test "rule 6: a skip naming an absent column halts :source_skip_stale" do
      assert {:error,
              %AshReplicant.Error{
                reason: :source_skip_stale,
                shape: "public.orders(audit_note)"
              }} =
               Coverage.evaluate(census_no_audit(), facts(), [])
    end

    test "rule 7: a source type outside the target's allowed set halts :source_type_invalid" do
      census =
        put_in(census(), [@table, :columns], [
          %{name: "id", type: "text"},
          %{name: "note", type: "text"},
          %{name: "external_code", type: "int8"},
          %{name: "audit_note", type: "text"}
        ])

      assert {:error,
              %AshReplicant.Error{
                reason: :source_type_invalid,
                shape: "public.orders(external_code:int8)"
              }} =
               Coverage.evaluate(census, facts(), [])
    end

    test "rule 7: matching arrays compare elements; unknown scalar types are left to Ash" do
      facts =
        put_in(facts(), [@table, :target_types], %{
          "id" => :string,
          "note" => {:array, :integer},
          "external_code" => SomeCustom.UnknownType,
          "audit_note" => :string
        })

      census =
        put_in(census(), [@table, :columns], [
          %{name: "id", type: "text"},
          %{name: "note", type: "_int4"},
          %{name: "external_code", type: "citext"},
          %{name: "audit_note", type: "text"}
        ])

      assert :ok = Coverage.evaluate(census, facts, [])
    end

    test "rule 7: scalar and array shapes must match in both directions" do
      for {target_type, source_type} <- [
            {{:array, Ash.Type.String}, "text"},
            {Ash.Type.String, "_text"}
          ] do
        facts = put_in(facts(), [@table, :target_types, "note"], target_type)

        census =
          update_in(census(), [@table, :columns], fn columns ->
            Enum.map(columns, fn
              %{name: "note"} = column -> %{column | type: source_type}
              column -> column
            end)
          end)

        assert {:error, %AshReplicant.Error{reason: :source_type_invalid}} =
                 Coverage.evaluate(census, facts, [])
      end
    end

    test "rule 10: a tenant-scoped table without FULL identity halts :source_replica_identity" do
      facts = put_in(facts(), [@table, :tenant?], true)

      assert {:error,
              %AshReplicant.Error{reason: :source_replica_identity, shape: "public.orders=d"}} =
               Coverage.evaluate(census(), facts, [])
    end

    test "rule 10: a tenant-scoped table WITH FULL identity passes" do
      facts = put_in(facts(), [@table, :tenant?], true)
      census = put_in(census(), [@table, :relreplident], "f")

      assert :ok = Coverage.evaluate(census, facts, [])
    end

    test "rule 10: every append source requires FULL identity for delete payloads" do
      facts = put_in(facts(), [@table, :append?], true)

      assert {:error,
              %AshReplicant.Error{reason: :source_replica_identity, shape: "public.orders=d"}} =
               Coverage.evaluate(census(), facts, [])

      census = put_in(census(), [@table, :relreplident], "f")
      assert :ok = Coverage.evaluate(census, facts, [])
    end

    test "rule 10: an SCD2 table whose business key is NOT the source PK requires FULL" do
      facts =
        facts()
        |> put_in([@table, :scd2?], true)
        |> put_in([@table, :business_key], ["external_code"])

      assert {:error, %AshReplicant.Error{reason: :source_replica_identity}} =
               Coverage.evaluate(census(), facts, [])

      census = put_in(census(), [@table, :relreplident], "f")
      assert :ok = Coverage.evaluate(census, facts, [])
    end

    test "rule 10: an SCD2 table whose business key IS the source PK needs no FULL" do
      facts =
        facts()
        |> put_in([@table, :scd2?], true)
        |> put_in([@table, :business_key], ["id"])

      assert :ok = Coverage.evaluate(census(), facts, [])
    end
  end

  describe "replica_identity_check/2 — rule 10 judged on its own" do
    # `evaluate/3` short-circuits and runs rule 10 LAST, so any earlier
    # violation hides the replica-identity verdict. The operator diagnosis
    # surface must distinguish the two, so rule 10 is reachable alone — the
    # SAME rule body, never a second copy.
    test "a violation earlier in evaluate/3 hides the replica-identity verdict" do
      facts = put_in(facts(), [@table, :tenant?], true)

      census =
        put_in(census(), [@table, :columns], [
          %{name: "id", type: "text"},
          %{name: "note", type: "text"},
          %{name: "external_code", type: "text"},
          %{name: "audit_note", type: "text"},
          %{name: "added_later", type: "text"}
        ])

      assert {:error, %AshReplicant.Error{reason: :source_column_unmapped}} =
               Coverage.evaluate(census, facts, [])

      assert {:error,
              %AshReplicant.Error{reason: :source_replica_identity, shape: "public.orders=d"}} =
               Coverage.replica_identity_check(census, facts)
    end

    test "it agrees with evaluate/3 when replica identity is the only violation" do
      facts = put_in(facts(), [@table, :tenant?], true)

      # Splode stamps each exception with its own stacktrace, so compare the
      # structural verdict rather than the struct.
      assert {:error, %AshReplicant.Error{reason: alone, shape: alone_shape}} =
               Coverage.replica_identity_check(census(), facts)

      assert {:error, %AshReplicant.Error{reason: ^alone, shape: ^alone_shape}} =
               Coverage.evaluate(census(), facts, [])
    end

    test "a satisfied replica identity passes" do
      facts = put_in(facts(), [@table, :tenant?], true)
      census = put_in(census(), [@table, :relreplident], "f")

      assert :ok = Coverage.replica_identity_check(census, facts)
    end

    test "a missing declared table is structural, never an exception" do
      assert {:error, %AshReplicant.Error{reason: :source_table_missing, shape: "public.orders"}} =
               Coverage.replica_identity_check(%{}, facts())
    end
  end

  describe "assert_change!/3 — streaming column accounting" do
    test "an all-accounted change passes" do
      change = %Replicant.Change{
        op: :insert,
        schema: "public",
        table: "orders",
        columns: [
          %Replicant.Change.Column{name: "id"},
          %Replicant.Change.Column{name: "audit_note"}
        ]
      }

      assert :ok = Coverage.assert_change!(facts(), MapSet.new(), change)
    end

    test "an unaccounted column halts before any write" do
      change = %Replicant.Change{
        op: :insert,
        schema: "public",
        table: "orders",
        columns: [
          %Replicant.Change.Column{name: "id"},
          %Replicant.Change.Column{name: "surprise"}
        ]
      }

      assert_raise AshReplicant.Error, ~r/source_column_unmapped.*orders\(surprise\)/, fn ->
        Coverage.assert_change!(facts(), MapSet.new(), change)
      end
    end

    test "an unmapped table halts unless ignored" do
      change = %Replicant.Change{op: :insert, schema: "public", table: "extra", columns: []}

      assert_raise AshReplicant.Error, ~r/source_table_unmapped.*public\.extra/, fn ->
        Coverage.assert_change!(facts(), MapSet.new(), change)
      end

      assert :ok =
               Coverage.assert_change!(facts(), MapSet.new([{"public", "extra"}]), change)
    end
  end

  describe "assert_record_columns!/5 — snapshot accounting (record keys)" do
    test "an all-accounted record passes" do
      assert :ok =
               Coverage.assert_record_columns!(facts(), MapSet.new(), "public", "orders", %{
                 "id" => "1",
                 "audit_note" => "x"
               })
    end

    test "an unaccounted record key halts" do
      assert_raise AshReplicant.Error, ~r/source_column_unmapped.*orders\(surprise\)/, fn ->
        Coverage.assert_record_columns!(facts(), MapSet.new(), "public", "orders", %{
          "id" => "1",
          "surprise" => "x"
        })
      end
    end
  end

  describe "source_mapped_set/1 — destination-only snapshot metadata" do
    test "provenance attributes are never classified as source columns" do
      assert Coverage.source_mapped_set(AshReplicant.Test.SnapOrder) ==
               MapSet.new(["id", "note"])
    end
  end

  describe "source_mapped_set/1 — destination-only append metadata" do
    test "excludes identity, origin, attempt, and logical-message payload attributes" do
      assert Coverage.source_mapped_set(AshReplicant.Test.OrderEvent) ==
               MapSet.new(["id", "note", "body"])
    end
  end

  describe "SQL builders" do
    test "the identity probe reads the system identifier on every supported release" do
      sql = Coverage.sql_identity_probe()

      assert sql =~ "server_version_num"
      assert sql =~ "pg_control_system"
      assert sql =~ "current_database()"
      refute sql =~ "170000"
      refute sql =~ "ELSE NULL"
    end

    test "the release probe reads the version independently of the identity catalogs" do
      sql = Coverage.sql_release_probe()

      assert sql =~ "server_version_num"
      refute sql =~ "pg_control_system"
      refute sql =~ ";"
    end

    test "the relreplident census mirrors pk_columns' join shape with $1 binding" do
      sql = Coverage.sql_relreplident()

      assert sql =~ "pg_publication_tables"
      assert sql =~ "ANY($1)"
      assert sql =~ "relreplident"
    end
  end

  describe "probe_identity_check/2" do
    @expected_identity %{system_identifier: "741852963", database: "source_db"}

    test "requires the system identifier instead of accepting a database-only match" do
      assert {:error, %AshReplicant.Error{reason: :source_identity_mismatch}} =
               Coverage.probe_identity_check(
                 %{system_identifier: nil, database: "source_db"},
                 @expected_identity
               )
    end

    test "accepts the exact system and database identity" do
      assert :ok = Coverage.probe_identity_check(@expected_identity, @expected_identity)
    end
  end

  # --- fixtures ---

  defp other_fact,
    do:
      {@other,
       %{
         resource: AshReplicant.Test.Order,
         mapped: MapSet.new(),
         skips: MapSet.new(),
         target_types: %{},
         tenant?: false,
         append?: false,
         scd2?: false,
         business_key: []
       }}

  defp census_with_extra,
    do:
      Map.put(census(), {"public", "extra"}, %{
        columns: [%{name: "id", type: "text"}],
        relreplident: "d",
        pk: ["id"]
      })

  defp census_no_audit,
    do:
      put_in(census(), [@table, :columns], [
        %{name: "id", type: "text"},
        %{name: "note", type: "text"},
        %{name: "external_code", type: "text"}
      ])
end

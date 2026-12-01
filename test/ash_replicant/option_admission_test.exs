# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.OptionAdmissionTest do
  use ExUnit.Case, async: true

  alias AshReplicant.{Census, Install}

  test "sink macro refuses maps, nil, and malformed routing without printing the supplied value" do
    for {suffix, routes} <- [
          {:Map, "%{}"},
          {:Nil, "nil"},
          {:Malformed, ~s(["fixture-route-value"])}
        ] do
      error =
        assert_raise ArgumentError, ~r/:message_routes/, fn ->
          Code.compile_string("""
          defmodule AshReplicant.OptionAdmissionTest.#{suffix}Sink do
            use AshReplicant.Sink,
              repo: AshReplicant.TestRepo,
              domains: [],
              checkpoint_resource: AshReplicant.Test.Checkpoint,
              slot_name: "option_admission",
              message_routes: #{routes}
          end
          """)
        end

      refute Exception.message(error) =~ "fixture-route-value"
    end
  end

  test "an invalid literal fails compilation even when another option is deferred" do
    error =
      assert_raise ArgumentError, "AshReplicant.Sink has invalid :domains", fn ->
        Code.compile_string("""
        defmodule AshReplicant.OptionAdmissionTest.InvalidLiteralSink do
          use AshReplicant.Sink,
            repo: AshReplicant.TestRepo,
            domains: "fixture-invalid-domains",
            checkpoint_resource: AshReplicant.Test.Checkpoint,
            slot_name: Application.fetch_env!(:ash_replicant, :missing_literal_test_slot)
        end
        """)
      end

    refute Exception.message(error) =~ "fixture-invalid-domains"
  end

  test "an invalid runtime option fails value-free when the sink reads it" do
    key = :invalid_runtime_test_slot
    Application.delete_env(:ash_replicant, key)
    on_exit(fn -> Application.delete_env(:ash_replicant, key) end)

    [{sink, _bytecode}] =
      Code.compile_string("""
      defmodule AshReplicant.OptionAdmissionTest.InvalidRuntimeSink do
        use AshReplicant.Sink,
          repo: AshReplicant.TestRepo,
          domains: [AshReplicant.Test.Domain],
          checkpoint_resource: AshReplicant.Test.Checkpoint,
          slot_name: Application.fetch_env!(:ash_replicant, #{inspect(key)})
      end
      """)

    Application.put_env(:ash_replicant, key, {:invalid, "fixture-invalid-runtime-slot"})

    error =
      assert_raise ArgumentError, "AshReplicant.Sink has invalid :slot_name", fn ->
        sink.__ash_replicant_config__()
      end

    refute Exception.message(error) =~ "fixture-invalid-runtime-slot"

    assert {:error, :sink_required} =
             AshReplicant.start_link(
               sink: sink,
               connection: [database: "postgres"],
               publication: "fixture_runtime_pub",
               source_identity: [system_identifier: "741852963", database: "postgres"]
             )
  end

  test "checkpoint macro refuses a misspelled authorizers option" do
    assert_raise ArgumentError, ~r/:authorisers/, fn ->
      Code.compile_string("""
      defmodule AshReplicant.OptionAdmissionTest.Checkpoint do
        use AshReplicant.Checkpoint,
          repo: AshReplicant.TestRepo,
          domain: AshReplicant.Test.Domain,
          authorisers: []
      end
      """)
    end
  end

  test "duplicate census fields fail closed instead of selecting one" do
    assert {:error, :census_options_invalid} =
             Census.options(census: [enabled?: false, enabled?: true])
  end

  test "the install planner returns structural errors for missing and unknown options" do
    assert {:error, %Install.Error{reason: :options_invalid, detail: %{field: :prefix}}} =
             Install.plan(otp_app: :ash_replicant)

    assert {:error, %Install.Error{reason: :options_invalid} = error} =
             Install.validate_options(%{unexpected: "fixture-flag-value"})

    assert error.detail == %{field: :unexpected, problem: :unknown}
    assert Exception.message(error) =~ ":unexpected"
    refute Exception.message(error) =~ "fixture-flag-value"
  end
end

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

    assert Exception.message(error) =~ ":unexpected"
    refute Exception.message(error) =~ "fixture-flag-value"
  end
end

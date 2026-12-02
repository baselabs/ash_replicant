# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.MixProject do
  use Mix.Project

  @version "4.0.0"
  @source_url "https://github.com/baselabs/ash_replicant"
  @ash_requirement ">= 3.38.1 and < 4.0.0-0"
  @replicant_requirement ">= 3.1.0 and < 4.0.0-0"
  @ash_onetime_requirement ">= 1.3.2 and < 2.0.0-0"

  @ash_postgres_requirement "~> 2.13"
  @ash_cloak_requirement ">= 0.4.0 and < 1.0.0-0"
  @igniter_requirement ">= 0.8.4 and < 1.0.0-0"
  @spark_requirement "~> 2.7.0"
  @splode_requirement "~> 0.3"
  @jason_requirement "~> 1.4"
  @telemetry_requirement "~> 1.4.0"
  @postgrex_requirement "~> 0.23"
  @db_connection_requirement ">= 2.10.3 and < 3.0.0-0"
  @ymlr_requirement "~> 5.1.6"
  @simple_sat_requirement "~> 0.1"

  def project do
    [
      app: :ash_replicant,
      version: @version,
      elixir: "~> 1.20.3",
      elixirc_paths: elixirc_paths(Mix.env()),
      test_elixirc_options: [debug_info: true],
      test_ignore_filters: [&String.starts_with?(&1, "test/fixtures/")],
      consolidate_protocols: Mix.env() != :test,
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps() |> select_requirements(),
      # EEF-CVE-2026-95105 affects only Cloak's AES-CTR cipher; ash_replicant configures
      # AES-GCM only, enforced by test/cloak_cipher_guard_test.exs.
      # Cloak has no fixed release yet; remove this entry and upgrade when it ships.
      hex: [ignore_advisories: ["EEF-CVE-2026-95105"]],
      # `:cloak` is a `runtime: false` dep, so it is absent from the default PLT
      # application tree. Without it in the PLT, dialyzer has no type info for the
      # `Cloak.Vault` module and emits `unknown_function` warnings against cloak's
      # own `use Cloak.Vault` macro body (surfaced via our test vaults). Adding it
      # to `plt_add_apps` pre-analyzes cloak so those external warnings resolve.
      dialyzer: [plt_add_apps: [:mix, :ex_unit, :cloak], plt_local_path: "priv/plts"],
      package: package(),
      docs: &docs/0,
      name: "AshReplicant",
      source_url: @source_url,
      description:
        "An Ash-native Replicant.Sink adapter: effect-once CDC mirroring into AshPostgres resources."
    ]
  end

  def cli, do: [preferred_envs: [credo: :test, dialyzer: :test]]

  def application, do: [mod: {AshReplicant.Application, []}, extra_applications: [:logger]]

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      # Security floor: EEF-CVE-2026-120299 is fixed in Ash 3.38.1, and
      # EEF-CVE-2026-124283 is fixed in Ash 3.38.0.
      {:ash, @ash_requirement},
      # The committed test migrations match the reviewed compatibility lock's
      # generator. The drift report checks newer upstream releases separately.
      {:ash_postgres, @ash_postgres_requirement},
      {:ash_onetime, @ash_onetime_requirement},
      # Security floor: EEF-CVE-2026-81319 and EEF-CVE-2026-81322 affect
      # every ash_cloak release below 0.4.0; a consumer must not be able
      # to resolve to a vulnerable one.
      {:ash_cloak, @ash_cloak_requirement},
      {:replicant, @replicant_requirement},
      # The install codemod surface (I01). OPTIONAL for consumers and at
      # runtime: `mix ash_replicant.install` compiles to an actionable stub when
      # Igniter is absent, so no shipped library code depends on it.
      {:igniter, @igniter_requirement, optional: true},
      {:spark, @spark_requirement},
      {:splode, @splode_requirement},
      {:jason, @jason_requirement},
      {:telemetry, @telemetry_requirement},
      {:postgrex, @postgrex_requirement},
      # Security floor: EEF-CVE-2026-133555 is fixed in DBConnection 2.10.3.
      {:db_connection, @db_connection_requirement},
      {:ymlr, @ymlr_requirement},
      {:simple_sat, @simple_sat_requirement},
      {:ex_doc, "== 0.40.4", only: [:dev, :test], runtime: false},
      {:ex_check, "== 0.17.1", only: [:dev, :test], runtime: false},
      {:cloak, "~> 1.1", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:sobelow, "== 0.19.0", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false}
    ]
  end

  defp select_requirements(dependencies) do
    selectors = %{
      ash: "ASH_REPLICANT_ASH_VERSION",
      replicant: "ASH_REPLICANT_REPLICANT_VERSION",
      ash_onetime: "ASH_REPLICANT_ONETIME_VERSION"
    }

    Enum.map(dependencies, fn dependency ->
      selector = selectors[elem(dependency, 0)]
      requirement = elem(dependency, 1)

      case selector && System.get_env(selector) do
        value when value in [nil, "", "latest"] ->
          dependency

        value ->
          with {:ok, _version} <- Version.parse(value),
               true <- Version.match?(value, requirement) do
            put_elem(dependency, 1, "== #{value}")
          else
            _ -> raise "#{selector} must be a semantic version matching #{requirement}"
          end
      end
    end)
  end

  defp aliases do
    [
      "spark.cheat_sheets": ["spark.cheat_sheets --extensions AshReplicant.Resource"],
      "deps.audit": ["deps.unlock --check-unused", "hex.audit", "deps.audit"]
    ]
  end

  defp package do
    [
      maintainers: ["rjpalermo"],
      licenses: ["MIT"],
      files:
        ~w(lib .formatter.exs mix.exs README.md LICENSE LICENSES/MIT.txt NOTICE NOTICE.license CHANGELOG.md usage-rules.md documentation docs/adr/0027-postgresql-server-support.md),
      links: %{"GitHub" => @source_url, "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"}
    ]
  end

  defp docs do
    [
      main: "readme",
      # EPUB embeds build time; HTML and Markdown are reproducible.
      formatters: ["html", "markdown"],
      source_ref: "baselabs_ash_replicant-v#{@version}",
      extras: [
        {"README.md", title: "Home"},
        "documentation/tutorials/get-started.md",
        "documentation/tutorials/ash-replicant-tour.livemd",
        "documentation/topics/about/architecture.md",
        "documentation/topics/about/compatibility.md",
        "documentation/topics/delivery/effect-once.md",
        "documentation/topics/delivery/checkpoints.md",
        "documentation/topics/delivery/destination-boundary.md",
        "documentation/topics/delivery/append-log.md",
        "documentation/topics/delivery/logical-messages.md",
        "documentation/topics/resources/tenancy-and-sensitive-data.md",
        "documentation/topics/resources/scd2-history.md",
        "documentation/topics/resources/snapshot-provenance.md",
        "documentation/topics/operations/pipeline-admission.md",
        "documentation/topics/operations/source-coverage.md",
        "documentation/topics/operations/runtime-status.md",
        "documentation/topics/operations/recovery-horizons.md",
        "documentation/how-to/install.md",
        "documentation/how-to/diagnose.md",
        "documentation/how-to/recover.md",
        "documentation/how-to/upgrade.md",
        {"documentation/dsls/DSL-AshReplicant.Resource.md",
         search_data: Spark.Docs.search_data_for(AshReplicant.Resource)},
        "usage-rules.md",
        "CHANGELOG.md",
        "LICENSE",
        "docs/adr/0027-postgresql-server-support.md"
      ],
      groups_for_extras: [
        Tutorials: ~r"^documentation/tutorials/",
        Overview: ~r"^documentation/topics/about/",
        Delivery: ~r"^documentation/topics/delivery/",
        Resources: ~r"^documentation/topics/resources/",
        Operations: ~r"^documentation/topics/operations/",
        "How-to": ~r"^documentation/how-to/",
        Reference: ~r"^(documentation/dsls/|usage-rules\.md$)",
        About: ["CHANGELOG.md", "LICENSE", "docs/adr/0027-postgresql-server-support.md"]
      ],
      groups_for_modules: [
        Pipelines: [AshReplicant, AshReplicant.Pipeline, AshReplicant.PipelineOwner],
        Resources: [
          AshReplicant.Resource,
          AshReplicant.Resource.Info,
          AshReplicant.Checkpoint,
          AshReplicant.Sink
        ],
        "Destination effects": [
          AshReplicant.DestinationParticipant,
          AshReplicant.Notifier,
          AshReplicant.Snapshot.MarkSeen
        ],
        Operations: [
          AshReplicant.Doctor,
          AshReplicant.Doctor.Check,
          AshReplicant.Doctor.Report,
          AshReplicant.Error,
          AshReplicant.Status,
          AshReplicant.Telemetry
        ]
      ]
    ]
  end
end

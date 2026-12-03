<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Compatibility

Check the supported runtime, database roles, and dependency requirements before
deploying or upgrading AshReplicant.

## Supported foundation

| Runtime or database | Range | Floor | Reason |
|---|---|---|---|
| Elixir and Erlang/OTP | Elixir `~> 1.20.3` on Erlang/OTP 29 | Elixir 1.20.3 | Supported runtime. |
| Source PostgreSQL | 15 through 19 | 15 | Logical WAL with pgoutput or pglogical 2.4.8. |
| AshPostgres destination PostgreSQL | 16 through 18 | 16 | Destination storage and transaction support. |

Activation and diagnosis use Replicant's source version check. They refuse an
unsupported source with `:source_release_unsupported`. See the
[PostgreSQL support decision](../../../docs/adr/0027-postgresql-server-support.md)
and the [decoder options](../operations/pipeline-admission.md).

| Dependency | Range | Floor | Current lock | Reason |
|---|---|---|---|---|
| `ash` | `>= 3.39.0 and < 4.0.0-0` | 3.39.0 | 3.39.0 | Runtime policy and atomic bulk action authorization fixes. The upper bound excludes Ash 4 prereleases. [EEF-CVE-2026-126333](https://osv.dev/vulnerability/EEF-CVE-2026-126333), [EEF-CVE-2026-135701](https://osv.dev/vulnerability/EEF-CVE-2026-135701), [EEF-CVE-2026-137159](https://osv.dev/vulnerability/EEF-CVE-2026-137159) |
| `ash_postgres` | `~> 2.13` | 2.13.0 declared | 2.15.2 | Destination data layer. The reviewed lock uses AshSql 0.8.8. |
| `spark` | `~> 2.7.0` | 2.7.6 effective | 2.7.9 | Ash raises the lower bound for the Spark resource DSL. |
| `replicant` | `>= 4.0.0 and < 5.0.0-0` | 4.0.0 | 4.0.0 | Source decoders, replication origin filtering, and transport. |
| `postgrex` | `~> 0.23` | 0.23.0 | 0.23.0 | Source connections match the Replicant dependency. |
| `db_connection` | `>= 2.10.3 and < 3.0.0-0` | 2.10.3 | 2.10.3 | Doctor classifies connection errors. [EEF-CVE-2026-133555](https://osv.dev/vulnerability/EEF-CVE-2026-133555) |
| `ash_onetime` | `>= 1.3.2 and < 2.0.0-0` | 1.3.2 | 1.5.0 | Local action idempotency and message replay. The upper bound preserves the 1.x action contract. |
| `ash_cloak` | `>= 0.4.0 and < 1.0.0-0` | 0.4.0 | 0.4.0 | Safe decrypted-term handling and sensitive action arguments. [EEF-CVE-2026-81319](https://osv.dev/vulnerability/EEF-CVE-2026-81319), [EEF-CVE-2026-81322](https://osv.dev/vulnerability/EEF-CVE-2026-81322) |
| `igniter` | `>= 0.8.4 and < 1.0.0-0` | 0.8.4 | 0.8.5 | Optional installer and upgrade codemods. |
| `jason` | `~> 1.4` | 1.4.0 declared | 1.4.5 | JSON encoding and decoding. |
| `simple_sat` | `~> 0.1` | 0.1.0 declared | 0.1.4 | Ash policy solver. |
| `splode` | `~> 0.3` | 0.3.0 declared | 0.3.3 | Structural errors. |
| `telemetry` | `~> 1.4.0` | 1.4.0 declared | 1.4.3 | Event delivery. |
| `ymlr` | `~> 5.1.6` | 5.1.6 declared | 5.1.6 | Diagnosis report formatting. |

The Ash floor also includes fixes for
[atom-table exhaustion (3.34.3)](https://osv.dev/vulnerability/EEF-CVE-2026-94201),
[related-resource reads (3.34.6)](https://osv.dev/vulnerability/EEF-CVE-2026-101028),
[limited through relationships (3.37.1)](https://osv.dev/vulnerability/EEF-CVE-2026-114214),
[attribute-multitenant upserts (3.37.2)](https://osv.dev/vulnerability/EEF-CVE-2026-96581),
[keyset cursor decoding (3.38.0)](https://osv.dev/vulnerability/EEF-CVE-2026-124283),
and [storage-cast input safety (3.38.1)](https://osv.dev/vulnerability/EEF-CVE-2026-120299).

See the [upgrade guide](../../how-to/upgrade.md) for steps required by an
existing deployment.

<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Diagnose a pipeline

Run preflight before activation and doctor against a deployed pipeline.
Both report the state of the configured pipeline without writing.

```bash
# Before the first activation — no checkpoint is read, so this is correct on a
# fresh install.
mix ash_replicant.preflight --pipeline MyApp.Replicant.Pipeline

# Once deployed — everything above, plus checkpoint state, contract drift, and
# runtime readiness.
mix ash_replicant.doctor --pipeline MyApp.Replicant.Pipeline

# The same report as JSON, for a monitoring caller.
mix ash_replicant.doctor --pipeline MyApp.Replicant.Pipeline --format json
```

Both commands use the generated pipeline's admitted start options. The Mix
tasks check the pipeline marker in the BEAM export table before loading the
named module.

In-process, call `AshReplicant.preflight/1` or `AshReplicant.doctor/1` with the
same options as `AshReplicant.start_link/1`. Both return an
`AshReplicant.Doctor.Report`.

### It performs no writes

The diagnostic path checks read-only behavior in three places.

1. Every source statement passes a fail-closed read-only admission. Leading
   `SELECT` only, no statement separator, no write verb, no row lock, and no
   session-escaping function (`set_config`, `dblink*`).
2. The probe connection is opened with `default_transaction_read_only=on`, so
   PostgreSQL rejects writes with `read_only_sql_transaction`.
3. The destination checkpoint is read through its `:read` action with
   `authorize?: false` and **no lock**.

The task uses available destination Repo state and does not start a
pipeline. Runtime checks that need an unavailable Repo are skipped.

### What the report distinguishes

Text and JSON render the same result. The reason identifies the failure class.

| Class | Reasons |
|---|---|
| Missing privileges | `privilege_replication_missing`, `privilege_select_missing`, `privilege_probe_missing` |
| Unknown checkpoint state | `checkpoint_state_unknown`, `checkpoint_state_key_unknown` |
| Replica identity | `source_replica_identity`, judged independently of the rest of coverage |
| Retention horizon | `retention_extended` → `retention_at_risk` → `retention_lost` |
| Contract drift | `contract_drift` reports the classifier's own reason (`publication`, `origin`, `relation_removed`, `stored_contract_invalid`, …) |
| Version mismatch | `dependency_version_mismatch`, `dependency_missing`, `source_release_unsupported` |
| Origin filter unsupported | `source_release` fails with `origin_unsupported` for pgoutput local-only filtering on PostgreSQL 15. The remaining source catalog checks are skipped. |

Reports use closed reason codes and exclude connection options, publication
names, source identities, slot names, watermarks, and row values. A check
that needs an unreachable source or an unavailable Repo reports `skipped`
with the reason. If a connected server rejects a catalog statement,
reachability still passes and the affected checks report `source_probe_failed`.

See the [retention signals](../topics/operations/recovery-horizons.md#retention-signals)
for the required operator action at each horizon.

### Exit codes

| Code | Meaning |
|---|---|
| `0` | Every check passed. |
| `1` | At least one check failed. |
| `2` | Warnings only. |
| `3` | The invocation could not be diagnosed because of a missing, unknown, or unconfigured `--pipeline`, or an unknown flag. |

Runtime readiness is node-local. For a configured invocation, the Mix
task runs in its own process and reports `generation_absent`. Call
`AshReplicant.doctor/1` inside the running application for its live status.

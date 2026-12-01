<!--
SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC

SPDX-License-Identifier: MIT
-->

# Source coverage and replica identity

Use this guide to map or ignore every relation in the selected table set and
provide the old-row data needed by your sink.

The source check runs at activation on a short-lived, identity-verified
connection. It checks membership again at reconnect. If the source is
unreachable at activation, the pipeline retries the connection and checks
coverage before the first checkpoint advance. A full
[census](pipeline-admission.md#continuous-invariant-census) also runs
between reconnects.

## Map or ignore every source relation

Map each relation in the selected publication or replication set or list it
in `ignored_sources` on the sink. Entries are unique `schema.table` strings.
An ignore that overlaps a mapping fails activation. Doctor reports a
never-matching ignore as `ignore_never_matches`.

Map or skip each selected column. A delivered unmapped column halts with
`:source_column_unmapped`. A missing declared column or an unknown `skip`
entry fails activation. Coverage checks scalar, array, and known target types
(`:source_type_invalid`). Custom target types still cast and validate each row.

## Supply full old rows where required

Set `REPLICA IDENTITY FULL` on append-log sources, tenant-scoped sources, and
SCD2 sources whose business key differs from the source primary key.
Activation reports `:source_replica_identity` when the required identity is
missing. A replica-identity change halts even with
`on_schema_change :ignore`. See [ADR-0008](https://github.com/baselabs/ash_replicant/blob/main/docs/adr/0008-strict-source-coverage.md).

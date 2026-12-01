# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

[
  # CI disables the Mix build lock for these serial checks.
  parallel: false,
  retry: false,
  tools: [
    # The repository's deps.audit alias includes these two checks.
    {:unused_deps, false},
    {:hex_audit, false},
    # Qualification runs Dialyzer against each compatibility lock.
    {:dialyzer, false},
    {:credo, command: "mix credo --strict"},
    # Report low-confidence findings in this library's non-controller code.
    {:sobelow, command: "mix sobelow --exit medium --no-router"},
    {:ex_doc, command: "mix docs --warnings-as-errors"},
    {:check_formatter, command: "mix spark.formatter --extensions AshReplicant.Resource --check"},
    {:reuse,
     command: [
       "pipx",
       "run",
       "--spec",
       "reuse[charset-normalizer]==6.3.0",
       "reuse",
       "lint",
       "-q"
     ]}
  ]
]

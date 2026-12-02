# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

# Use Mix's build path rules without entering the project or loading app config.
Mix.start()

Mix.Project.build_path()
|> Path.join("lib/*/ebin")
|> Path.wildcard()
|> Enum.reject(&(Path.basename(Path.dirname(&1)) == "ash_replicant"))
|> Code.prepend_paths()

# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule UpgradeFixture.Checkpoint do
  @moduledoc false
  use AshReplicant.Checkpoint,
    repo: UpgradeFixture.Repo,
    domain: UpgradeFixture.Domain
end

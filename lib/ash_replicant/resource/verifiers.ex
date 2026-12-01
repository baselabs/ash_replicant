# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.Resource.Verifiers do
  @moduledoc false

  alias Ash.Resource.Info
  alias Spark.Dsl.{Entity, Transformer}

  @spec location(map(), [atom()]) :: :erl_anno.anno() | nil
  def location(dsl, [:actions, action | _]) do
    case Info.action(dsl, action) do
      nil -> Transformer.get_section_anno(dsl, [:actions])
      entity -> Entity.anno(entity) || Transformer.get_section_anno(dsl, [:actions])
    end
  end

  def location(dsl, [section, option]) do
    Transformer.get_opt_anno(dsl, [section], option) ||
      Transformer.get_section_anno(dsl, [section])
  end

  def location(dsl, [:replicant]) do
    Transformer.get_section_anno(dsl, [:replicant]) ||
      Transformer.get_section_anno(dsl, [:multitenancy])
  end

  def location(dsl, [section | _rest]), do: Transformer.get_section_anno(dsl, [section])
  def location(_dsl, []), do: nil
end

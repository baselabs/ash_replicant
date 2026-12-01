# SPDX-FileCopyrightText: © 2026 BaseLabs Holdings LLC
#
# SPDX-License-Identifier: MIT

defmodule AshReplicant.Options do
  @moduledoc false

  @type problem :: {:invalid | :missing | :unknown | :duplicate, atom()}

  @spec validate(term(), Spark.Options.schema()) :: {:ok, keyword()} | {:error, problem()}
  def validate(options, schema) do
    case option_problem(options) do
      nil -> validate_schema(options, schema)
      problem -> {:error, problem}
    end
  end

  defp option_problem(options) do
    if Keyword.keyword?(options) do
      keys = Keyword.keys(options)

      case keys -- Enum.uniq(keys) do
        [] -> nil
        [key | _rest] -> {:duplicate, key}
      end
    else
      {:invalid, :options}
    end
  end

  defp validate_schema(options, schema) do
    case Spark.Options.validate(options, schema) do
      {:ok, validated} ->
        {:ok, validated}

      {:error, %Spark.Options.ValidationError{keys_path: [key | _rest]}} ->
        {:error, {:invalid, key}}

      {:error, %Spark.Options.ValidationError{key: key, keys_path: []}} ->
        # Spark can return a singleton list for an unknown key.
        key = key |> List.wrap() |> List.first()

        reason =
          cond do
            not Keyword.has_key?(options, key) -> :missing
            Keyword.has_key?(schema, key) or Keyword.has_key?(schema, :*) -> :invalid
            true -> :unknown
          end

        {:error, {reason, key}}
    end
  end

  @doc false
  def module_name(value) when is_atom(value) and value not in [nil, false, true], do: {:ok, value}
  def module_name(_value), do: {:error, "expected a module name"}

  @spec macro_options!(Macro.t(), Spark.Options.schema(), Macro.Env.t(), module()) :: keyword()
  def macro_options!(ast, schema, caller, owner) do
    evaluate!(
      fn ->
        {options, _binding} = Code.eval_quoted(ast, [], caller)
        options
      end,
      schema,
      owner
    )
  end

  @spec partition_macro_options!(
          Macro.t(),
          Spark.Options.schema(),
          Macro.Env.t(),
          module(),
          [atom()]
        ) :: {keyword(), keyword()}
  def partition_macro_options!(ast, schema, caller, owner, runtime_keys) do
    case option_problem(ast) do
      nil ->
        runtime =
          ast
          |> Keyword.take(runtime_keys)
          |> Enum.reject(fn {_key, expression} ->
            expression |> Macro.expand_literals(caller) |> Macro.quoted_literal?()
          end)

        runtime_keys = Keyword.keys(runtime)
        static_options = Keyword.drop(ast, runtime_keys)
        static_schema = Keyword.drop(schema, runtime_keys)

        {macro_options!(static_options, static_schema, caller, owner), runtime}

      problem ->
        raise_problem!(owner, problem)
    end
  end

  @doc false
  @spec evaluate!((-> term()), Spark.Options.schema(), module()) :: keyword()
  def evaluate!(options, schema, owner) do
    result =
      try do
        validate(options.(), schema)
      rescue
        _error -> {:error, {:invalid, :options}}
      catch
        _kind, _reason -> {:error, {:invalid, :options}}
      end

    case result do
      {:ok, validated} -> validated
      {:error, problem} -> raise_problem!(owner, problem)
    end
  end

  defp raise_problem!(owner, {reason, field}) do
    raise ArgumentError, "#{inspect(owner)} has #{reason} #{inspect(field)}"
  end
end

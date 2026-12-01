defmodule AshReplicant.Options do
  @moduledoc false

  @type problem :: {:invalid | :missing | :unknown | :duplicate, atom()}

  @spec validate(term(), Spark.Options.schema()) :: {:ok, keyword()} | {:error, problem()}
  def validate(options, schema) do
    if Keyword.keyword?(options) do
      keys = Keyword.keys(options)

      case keys -- Enum.uniq(keys) do
        [] -> validate_schema(options, schema)
        [key | _rest] -> {:error, {:duplicate, key}}
      end
    else
      {:error, {:invalid, :options}}
    end
  end

  defp validate_schema(options, schema) do
    case Spark.Options.validate(options, schema) do
      {:ok, validated} ->
        {:ok, validated}

      {:error, %Spark.Options.ValidationError{key: [key]}} when is_atom(key) ->
        {:error, {:unknown, key}}

      {:error, %Spark.Options.ValidationError{key: key, keys_path: []}} when is_atom(key) ->
        reason = if Keyword.has_key?(options, key), do: :invalid, else: :missing
        {:error, {reason, key}}

      {:error, %Spark.Options.ValidationError{keys_path: [key | _rest]}} when is_atom(key) ->
        {:error, {:invalid, key}}

      {:error, _error} ->
        {:error, {:invalid, :options}}
    end
  end

  @doc false
  def module_name(value) when is_atom(value) and value not in [nil, false, true], do: {:ok, value}
  def module_name(_value), do: {:error, "expected a module name"}

  @spec macro_options!(Macro.t(), Spark.Options.schema(), Macro.Env.t(), module()) :: keyword()
  def macro_options!(ast, schema, caller, owner) do
    options =
      try do
        {options, _binding} = Code.eval_quoted(ast, [], caller)
        options
      rescue
        _error -> raise ArgumentError, "#{inspect(owner)} has invalid :options"
      end

    case validate(options, schema) do
      {:ok, validated} -> validated
      {:error, {reason, field}} ->
        raise ArgumentError, "#{inspect(owner)} has #{reason} #{inspect(field)}"
    end
  end
end

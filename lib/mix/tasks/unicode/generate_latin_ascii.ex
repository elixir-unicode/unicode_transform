defmodule Mix.Tasks.Unicode.GenerateLatinAscii do
  @moduledoc """
  Generates the compiled `Unicode.Transform.LatinAscii` module from
  `priv/transforms/Latin-ASCII.xml`.

  The generated module replaces the cursor-based rule engine with
  direct pattern-matched function heads for O(1) codepoint lookup.

  The global filter, the set of marks to remove and the context they are
  removed in are all read from the rule file. The task raises if the file no
  longer has the shape the generated module implements, so that a rule is
  never silently dropped.

  ## Usage

      mix unicode.generate_latin_ascii

  """
  @shortdoc "Generate compiled Latin-ASCII transform module"

  use Mix.Task

  alias Unicode.Transform.Rule.{Comment, Conversion, Filter, Transform}

  @output_path "lib/unicode/transform/latin_ascii.ex"

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")

    xml_path = Path.join(Unicode.Transform.Loader.transforms_dir(), "Latin-ASCII.xml")
    data = Unicode.Transform.Loader.load_file(xml_path)

    {sets, conversions} =
      data.rules
      |> Unicode.Transform.Parser.parse()
      |> Enum.reject(&match?(%Comment{}, &1))
      |> split_rules()

    # Unescape pattern and replacement text
    mappings =
      conversions
      |> Enum.map(&mapping/1)
      # Sort by byte_size descending so longer patterns match first
      |> Enum.sort_by(fn {pattern, _} -> byte_size(pattern) end, :desc)

    source = generate_module(mappings, sets)

    File.write!(@output_path, source)
    Mix.shell().info("Generated #{@output_path} with #{length(mappings)} mappings")

    # Format the generated file
    Mix.Task.run("format", [@output_path])
    Mix.shell().info("Formatted #{@output_path}")
  end

  # The generated module implements exactly this sequence: a global filter, NFD,
  # removal of a run of marks after a context, NFC, then literal mappings.
  defp split_rules([
         %Filter{unicode_set: filter, direction: :forward},
         %Transform{forward: "NFD"},
         %Conversion{direction: :forward} = mark_rule,
         %Transform{forward: "NFC"}
         | conversions
       ]) do
    {Map.put(mark_sets(mark_rule), :filter, filter), conversions}
  end

  defp split_rules(_rules) do
    unsupported!("the rules do not start with a filter, NFD, a mark removal rule and NFC")
  end

  defp mark_sets(%Conversion{left: left, right: right}) do
    marks = String.trim_trailing(left.text || "", "+")

    if (is_nil(left.before_context) or left.after_context) || marks == left.text ||
         unescape(right.text) != "" do
      unsupported!("the mark removal rule is not of the form `context { marks+ → ;`")
    end

    %{base: left.before_context, marks: marks}
  end

  defp mapping(%Conversion{direction: :forward, left: left, right: right}) do
    pattern = unescape(left.text)

    if left.before_context || left.after_context || pattern == "" do
      unsupported!("the mapping for #{inspect(left.text)} is not a plain literal")
    end

    {pattern, unescape(right.text)}
  end

  defp mapping(rule) do
    unsupported!("#{inspect(rule)} is not a forward mapping")
  end

  @spec unsupported!(String.t()) :: no_return()
  defp unsupported!(reason) do
    Mix.raise("Latin-ASCII.xml cannot be compiled to function heads: #{reason}")
  end

  defp generate_module(mappings, sets) do
    function_heads =
      Enum.map_join(mappings, "\n", fn {pattern, replacement} ->
        generate_function_head(pattern, replacement)
      end)

    """
    defmodule Unicode.Transform.LatinAscii do
      @moduledoc \"\"\"
      Compiled Latin-ASCII transform for fast codepoint-level transliteration.

      Auto-generated from `priv/transforms/Latin-ASCII.xml`.
      Regenerate with: `mix unicode.generate_latin_ascii`

      This module replaces the cursor-based rule engine with direct
      pattern-matched function heads, achieving O(1) lookup per codepoint
      via the BEAM's pattern matching dispatch.

      \"\"\"

      require Unicode.Set

      @doc \"\"\"
      Transforms the Latin text in a string to ASCII.

      Only characters in the transform's filter (the Latin, Common and Inherited
      scripts, and the ideographic zero) are changed. Combining marks are removed
      when they follow a Latin letter or an ASCII digit. Text in any other script
      is returned as it was given, with its marks.

      ### Arguments

      * `string` — the input string.

      ### Returns

      The transliterated string. Bytes that are not valid UTF-8 are returned
      unchanged.

      ### Examples

          iex> Unicode.Transform.LatinAscii.transform("café")
          "cafe"

          iex> Unicode.Transform.LatinAscii.transform("Zoë Чайковский")
          "Zoe Чайковский"

      \"\"\"
      @spec transform(String.t()) :: String.t()
      def transform(string) do
        transform_runs(string, <<>>)
      end

      # The filter divides the string into runs. Each run that passes it is
      # transformed on its own; everything between them is copied verbatim.
      defp transform_runs(<<>>, acc) do
        acc
      end

      defp transform_runs(string, acc) do
        excluded = skip_included(string)
        rest = skip_excluded(excluded)
        run = leading(string, excluded)
        verbatim = leading(excluded, rest)

        transform_runs(rest, <<acc::binary, transform_run(run)::binary, verbatim::binary>>)
      end

      defp transform_run(run) do
        run
        |> String.normalize(:nfd)
        |> remove_marks(<<>>)
        |> String.normalize(:nfc)
        |> do_transform(<<>>)
      end

      # The part of `string` that comes before its suffix `rest`.
      defp leading(string, rest) do
        binary_part(string, 0, byte_size(string) - byte_size(rest))
      end

      defp skip_included(<<cp::utf8, rest::binary>> = string) do
        if included?(cp) do
          skip_included(rest)
        else
          string
        end
      end

      defp skip_included(string) do
        string
      end

      defp skip_excluded(<<cp::utf8, rest::binary>> = string) do
        if included?(cp) do
          string
        else
          skip_excluded(rest)
        end
      end

      defp skip_excluded(<<_invalid, rest::binary>>) do
        skip_excluded(rest)
      end

      defp skip_excluded(<<>>) do
        <<>>
      end

      # Remove every mark that directly follows a base character.
      defp remove_marks(<<cp::utf8, rest::binary>>, acc) do
        if base?(cp) do
          rest
          |> skip_marks()
          |> remove_marks(<<acc::binary, cp::utf8>>)
        else
          remove_marks(rest, <<acc::binary, cp::utf8>>)
        end
      end

      defp remove_marks(<<>>, acc) do
        acc
      end

      defp skip_marks(<<cp::utf8, rest::binary>> = string) do
        if mark?(cp) do
          skip_marks(rest)
        else
          string
        end
      end

      defp skip_marks(<<>>) do
        <<>>
      end

      # `Unicode.Set.match?/2` compiles to integer comparisons in a guard, and to
      # a much slower tree search anywhere else.
      defp included?(cp) when Unicode.Set.match?(cp, #{inspect(sets.filter)}) do
        true
      end

      defp included?(_cp) do
        false
      end

      defp base?(cp) when Unicode.Set.match?(cp, #{inspect(sets.base)}) do
        true
      end

      defp base?(_cp) do
        false
      end

      defp mark?(cp) when Unicode.Set.match?(cp, #{inspect(sets.marks)}) do
        true
      end

      defp mark?(_cp) do
        false
      end

      # Generated mapping rules (longest patterns first)
    #{function_heads}

      # Passthrough for unmatched codepoints
      defp do_transform(<<cp::utf8, rest::binary>>, acc) do
        do_transform(rest, <<acc::binary, cp::utf8>>)
      end

      defp do_transform(<<>>, acc), do: acc
    end
    """
  end

  defp generate_function_head(pattern, replacement) do
    pattern_escaped = inspect(pattern)
    replacement_escaped = inspect(replacement)

    "  defp do_transform(<<#{pattern_escaped}, rest::binary>>, acc), " <>
      "do: do_transform(rest, <<acc::binary, #{replacement_escaped}>>)"
  end

  # Unescape CLDR transform pattern/replacement text.
  # Handles \uXXXX, \UXXXXXXXX, \x, and 'quoted' literals.
  defp unescape(nil), do: ""
  defp unescape(text), do: do_unescape(text, "")

  defp do_unescape("", acc), do: acc

  defp do_unescape(<<"\\u", hex::binary-4, rest::binary>>, acc) do
    codepoint = String.to_integer(hex, 16)
    do_unescape(rest, acc <> <<codepoint::utf8>>)
  end

  defp do_unescape(<<"\\U", hex::binary-8, rest::binary>>, acc) do
    codepoint = String.to_integer(hex, 16)
    do_unescape(rest, acc <> <<codepoint::utf8>>)
  end

  defp do_unescape(<<"\\", char::utf8, rest::binary>>, acc) do
    do_unescape(rest, acc <> <<char::utf8>>)
  end

  defp do_unescape(<<"'", rest::binary>>, acc) do
    {quoted, remainder} = extract_quoted(rest)
    do_unescape(remainder, acc <> quoted)
  end

  defp do_unescape(<<char::utf8, rest::binary>>, acc) do
    do_unescape(rest, acc <> <<char::utf8>>)
  end

  defp extract_quoted(string, acc \\ "")
  defp extract_quoted("", acc), do: {acc, ""}
  defp extract_quoted(<<"'", rest::binary>>, acc), do: {acc, rest}

  defp extract_quoted(<<char::utf8, rest::binary>>, acc) do
    extract_quoted(rest, acc <> <<char::utf8>>)
  end
end

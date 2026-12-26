defmodule Unicode.Transform.Builtin do
  @moduledoc """
  Implements built-in transforms defined by the Unicode Standard.

  These transforms are not defined by rules but by operations
  in the Unicode Standard:

  * `Any-NFC`, `Any-NFD`, `Any-NFKC`, `Any-NFKD` — normalization forms.

  * `Any-Lower`, `Any-Upper`, `Any-Title` — case transformations.

  * `Any-Null` — identity (no effect).

  * `Any-Remove` — removes all characters.

  """

  @builtin_transforms %{
    "NFC" => :nfc,
    "NFD" => :nfd,
    "NFKC" => :nfkc,
    "NFKD" => :nfkd,
    "Any-NFC" => :nfc,
    "Any-NFD" => :nfd,
    "Any-NFKC" => :nfkc,
    "Any-NFKD" => :nfkd,
    "Lower" => :lower,
    "Upper" => :upper,
    "Title" => :title,
    "Any-Lower" => :lower,
    "Any-Upper" => :upper,
    "Any-Title" => :title,
    "Null" => :null,
    "Any-Null" => :null,
    "Remove" => :remove,
    "Any-Remove" => :remove,
    "Any-BreakInternal" => :null,
    "BreakInternal" => :null
  }

  @doc """
  Returns whether the given transform name is a built-in transform.

  ### Arguments

  * `name` — the transform name string.

  ### Returns

  `true` if the transform is built-in, `false` otherwise.

  """
  @spec builtin?(String.t()) :: boolean()
  def builtin?(name) do
    Map.has_key?(@builtin_transforms, normalize_name(name))
  end

  @doc """
  Applies a built-in transform to a string.

  ### Arguments

  * `string` — the input string.

  * `name` — the transform name.

  ### Returns

  The transformed string. Bytes that are not valid UTF-8 are returned
  unchanged, except by `Any-Remove`.

  ### Examples

      iex> Unicode.Transform.Builtin.apply("hello", "Upper")
      "HELLO"

      # NFD decomposes "Ä" (U+00C4) into "A" plus a combining diaeresis.
      iex> byte_size(Unicode.Transform.Builtin.apply("Ä", "NFD"))
      3

  """
  @spec apply(String.t(), String.t()) :: String.t()
  # Flat dispatch over the fixed set of built-in transforms; each branch is a
  # single operation and reads more clearly as one table than split functions.
  # credo:disable-for-next-line Credo.Check.Refactor.CyclomaticComplexity
  def apply(string, name) do
    case Map.get(@builtin_transforms, normalize_name(name)) do
      :nfc -> normalize(string, :nfc)
      :nfd -> normalize(string, :nfd)
      :nfkc -> normalize(string, :nfkc)
      :nfkd -> normalize(string, :nfkd)
      :lower -> String.downcase(string)
      :upper -> String.upcase(string)
      :title -> title_case(string)
      :null -> string
      :remove -> ""
      nil -> raise ArgumentError, "Unknown built-in transform: #{inspect(name)}"
    end
  end

  @doc """
  Returns `true` if the given name is a case transform (Upper, Lower, Title).

  ### Arguments

  * `name` — the transform name.

  ### Returns

  `true` if the transform is a case transform, `false` otherwise.

  """
  @spec case_transform?(String.t()) :: boolean()
  def case_transform?(name) do
    normalize_name(name) in ["Upper", "Any-Upper", "Lower", "Any-Lower", "Title", "Any-Title"]
  end

  @doc """
  Returns the inverse of a built-in transform name.

  ### Arguments

  * `name` — the transform name.

  ### Returns

  The inverse transform name, or `nil` if no inverse exists.

  """
  @spec inverse(String.t()) :: String.t() | nil
  # Flat dispatch mapping each built-in transform to its inverse; a single
  # case table is clearer than splitting the fixed mapping across functions.
  # credo:disable-for-next-line Credo.Check.Refactor.CyclomaticComplexity
  def inverse(name) do
    case normalize_name(name) do
      n when n in ["NFC", "Any-NFC"] -> "NFD"
      n when n in ["NFD", "Any-NFD"] -> "NFC"
      n when n in ["NFKC", "Any-NFKC"] -> "NFKD"
      n when n in ["NFKD", "Any-NFKD"] -> "NFKC"
      n when n in ["Lower", "Any-Lower"] -> "Upper"
      n when n in ["Upper", "Any-Upper"] -> "Lower"
      n when n in ["Title", "Any-Title"] -> "Lower"
      n when n in ["Null", "Any-Null"] -> "Null"
      n when n in ["Remove", "Any-Remove"] -> nil
      _ -> nil
    end
  end

  # Normalize a transform name for lookup
  defp normalize_name(name) do
    canonical =
      name
      |> String.trim()
      |> String.replace(~r/\(\)$/, "")
      |> String.trim()

    # Try exact match first, then case-insensitive
    if Map.has_key?(@builtin_transforms, canonical) do
      canonical
    else
      downcased = String.downcase(canonical)

      Enum.find_value(@builtin_transforms, canonical, fn {key, _val} ->
        String.downcase(key) == downcased && key
      end)
    end
  end

  # On OTP 28.5.0 and earlier `String.normalize/2` raises when an emoji is
  # followed by an invalid byte, so only valid text reaches it.
  defp normalize(string, form) do
    map_valid(string, &String.normalize(&1, form))
  end

  # The regular expression raises on invalid UTF-8, so only valid text is split
  # into words.
  defp title_case(string) do
    map_valid(string, &title_case_words/1)
  end

  defp title_case_words(string) do
    ~r/(\s+)/u
    |> Regex.split(string, include_captures: true)
    |> Enum.map_join("", &title_case_word/1)
  end

  # Apply `function` to each run of valid UTF-8, and copy the bytes between them.
  defp map_valid(string, function) do
    if String.valid?(string) do
      function.(string)
    else
      string
      |> String.chunk(:valid)
      |> Enum.map_join("", &map_chunk(&1, function))
    end
  end

  defp map_chunk(chunk, function) do
    if String.valid?(chunk) do
      function.(chunk)
    else
      chunk
    end
  end

  defp title_case_word(word) do
    case String.next_grapheme(word) do
      {first, rest} -> String.capitalize(first) <> String.downcase(rest)
      nil -> ""
    end
  end
end

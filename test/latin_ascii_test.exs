defmodule Unicode.Transform.LatinAsciiTest do
  @moduledoc """
  Tests adapted from the master branch's TransformTest module,
  which tested the old `Unicode.Transform.LatinAscii.transform/1` API.
  These now use the new `Unicode.Transform.transform/2` API.
  """
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Unicode.Transform.{Compiler, Engine, LatinAscii, Loader, Parser}

  doctest Unicode.Transform.LatinAscii

  describe "Latin-ASCII: French text" do
    test "transforms French accented text" do
      text = "Maître Corbeau, sur un arbre perché"
      expected = "Maitre Corbeau, sur un arbre perche"

      assert {:ok, ^expected} = Unicode.Transform.transform(text, from: :latin, to: :ascii)
    end
  end

  describe "Latin-ASCII: German text" do
    test "transforms German text with umlauts and eszett" do
      text =
        "Fach- und Berufsschulunterricht müssen allgemein verfügbar gemacht werden, und der Hochschulunterricht muß allen gleichermaßen entsprechend ihren Fähigkeiten offenstehen."

      expected =
        "Fach- und Berufsschulunterricht mussen allgemein verfugbar gemacht werden, und der Hochschulunterricht muss allen gleichermassen entsprechend ihren Fahigkeiten offenstehen."

      assert {:ok, ^expected} = Unicode.Transform.transform(text, from: :latin, to: :ascii)
    end
  end

  describe "Latin-ASCII: non-Latin text" do
    test "non-Latin text passes through unchanged" do
      text = "英りゃ師目需げ無若力にぱ覚再くふにあ輝筆ヘ気存ノ談対ぞぶ平第ムホ刻嗅がけ谷護供わがッも持受"

      {:ok, result} = Unicode.Transform.transform(text, from: :latin, to: :ascii)
      assert result == text
    end
  end

  describe "Latin-ASCII: non-breaking space" do
    test "non-breaking space becomes ASCII space" do
      assert {:ok, "There and Back Again"} =
               Unicode.Transform.transform("There\u00a0and Back\u00a0Again",
                 from: :latin,
                 to: :ascii
               )
    end
  end

  describe "Latin-ASCII: combining marks" do
    test "are kept after letters of other scripts" do
      for text <- ["й", "ї", "ё", "ή", "Καλημέρα", "Чайковский", "が", "и\u0301"] do
        assert LatinAscii.transform(text) == text
      end
    end

    test "are removed after Latin letters and ASCII digits, whatever their block" do
      for base <- ["a", "1"], mark <- ["\u0301", "\u0485", "\u064B", "\u3099", "\uFE0F"] do
        assert LatinAscii.transform(base <> mark) == base
      end

      assert LatinAscii.transform("e\u0302\u0301") == "e"
    end

    test "are kept after symbols and at the start of the text" do
      for text <- ["≠", "↚", "☃\u0301", "\u0301a"] do
        assert LatinAscii.transform(text) == text
      end
    end

    test "are kept when they belong to a script outside the filter" do
      assert LatinAscii.transform("a\u05B0") == "a\u05B0"
      assert LatinAscii.transform("a\u05B0\u0301") == "a\u05B0\u0301"
    end

    test "are treated by the script of each letter in mixed text" do
      assert LatinAscii.transform("йé") == "йe"
      assert LatinAscii.transform("éй") == "eй"
      assert LatinAscii.transform("Zoë Чайковский ή café") == "Zoe Чайковский ή cafe"
    end
  end

  describe "Latin-ASCII: text outside the filter" do
    test "is not normalized" do
      for text <- ["\uF900", "\u0958", "\uFB2A", "\u0438\u0306"] do
        assert LatinAscii.transform(text) == text
      end
    end

    test "excludes the ideographic zero, which is mapped" do
      assert LatinAscii.transform("〇") == "0"
    end
  end

  describe "Latin-ASCII: degenerate input" do
    test "returns the empty string unchanged" do
      assert LatinAscii.transform("") == ""
    end

    test "returns invalid UTF-8 bytes unchanged" do
      assert LatinAscii.transform(<<0xFF>>) == <<0xFF>>
      assert LatinAscii.transform(<<"é", 0xFF, "é">>) == <<"e", 0xFF, "e">>
      assert LatinAscii.transform(<<"é", 0xC3>>) == <<"e", 0xC3>>
    end
  end

  # The compiled module has to give the same result as the rule engine running
  # Latin-ASCII.xml. The engine is called directly because `transform/2` with
  # this transform ID uses the compiled module.
  describe "Latin-ASCII: compiled module and rule engine" do
    setup do
      {:ok, compiled: compile_rules()}
    end

    test "agree on every assigned codepoint", %{compiled: compiled} do
      0..0x10FFFF
      |> Stream.reject(&(&1 in 0xD800..0xDFFF or Unicode.category(&1) in [:Cn, :Co]))
      |> Stream.map(&<<&1::utf8>>)
      |> assert_same_as_engine(compiled)
    end

    test "agree on every nonspacing mark after each kind of base", %{compiled: compiled} do
      marks = Enum.filter(0x300..0x10FFFF, &nonspacing_mark?/1)

      inputs =
        for mark <- marks, base <- ["a", "1", "и", "=", "が"] do
          <<base::binary, mark::utf8>>
        end

      assert_same_as_engine(inputs, compiled)
    end

    property "agree on mixed text", %{compiled: compiled} do
      fragment =
        member_of(~w(a é Æ ß 1 ½ й и ή α が 〇 漢 豈 ש = ≠ \u0301 \u0308 \u05B0 \u064B) ++ [" "])

      check all(fragments <- list_of(fragment, max_length: 12), max_runs: 500) do
        text = Enum.join(fragments)
        assert LatinAscii.transform(text) == Engine.execute(text, compiled)
      end
    end
  end

  defp compile_rules do
    {path, :forward} = Loader.find_transform("Latin-ASCII")
    data = Loader.load_file(path)

    resolve = fn name, _direction ->
      flunk("Latin-ASCII is not expected to call the transform #{name}")
    end

    data.rules
    |> Parser.parse()
    |> Compiler.compile(:forward, resolve, %{source: "Latin", target: "ASCII"})
  end

  defp nonspacing_mark?(codepoint) do
    codepoint not in 0xD800..0xDFFF and Unicode.category(codepoint) == :Mn
  end

  defp assert_same_as_engine(inputs, compiled) do
    # The engine's regex cache belongs to the process that first uses it, so
    # start it here rather than in one of the tasks.
    Engine.execute("a", compiled)

    differences =
      inputs
      |> Stream.chunk_every(2_000)
      |> Task.async_stream(&differences(&1, compiled), timeout: :infinity)
      |> Enum.flat_map(fn {:ok, differences} -> differences end)

    assert differences == []
  end

  defp differences(inputs, compiled) do
    Enum.reject(inputs, fn input ->
      LatinAscii.transform(input) == Engine.execute(input, compiled)
    end)
  end
end

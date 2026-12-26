# Benchmark comparing Latin-ASCII performance across three code paths:
#   (a) Fast-path compiled module (Unicode.Transform.LatinAscii)
#   (b) Rule engine (Unicode.Transform.Engine) running Latin-ASCII.xml
#   (c) NIF (ICU utrans)
#
# The engine is called directly. `Unicode.Transform.transform/2` with the ID
# "Latin-ASCII" uses the compiled module, so it cannot be used to time the engine.
#
# Run with: UNICODE_TRANSFORM_NIF=true mix run bench/latin_ascii_benchmark.exs

unless Unicode.Transform.Nif.available?() do
  IO.puts("ERROR: NIF backend not available. Compile with UNICODE_TRANSFORM_NIF=true")
  System.halt(1)
end

char_source = "àáâãäåæçèéêëìíîïðñòóôõöøùúûüýþ"

generate_input = fn target_length ->
  chars = String.graphemes(char_source)

  Stream.cycle(chars)
  |> Enum.take(target_length)
  |> Enum.join()
end

lengths = [10, 50, 100]

{path, :forward} = Unicode.Transform.Loader.find_transform("Latin-ASCII")

compiled =
  Unicode.Transform.Loader.load_file(path).rules
  |> Unicode.Transform.Parser.parse()
  |> Unicode.Transform.Compiler.compile(:forward)

fast_path = &Unicode.Transform.LatinAscii.transform/1
engine = &Unicode.Transform.Engine.execute(&1, compiled)

nif = fn input ->
  {:ok, result} = Unicode.Transform.Nif.transform("Latin-ASCII", input, 0)
  result
end

# Warm each code path, and check that they do the same work.
for len <- lengths do
  input = generate_input.(len)
  expected = fast_path.(input)
  ^expected = engine.(input)
  ^expected = nif.(input)
end

IO.puts("=== Latin-ASCII: fast-path vs rule engine vs NIF ===\n")

benchee_scenarios =
  for len <- lengths,
      {label, fun} <- [{"fast-path", fast_path}, {"rule engine", engine}, {"nif", nif}],
      into: %{} do
    input = generate_input.(len)
    {"#{label} (#{len} chars)", fn -> fun.(input) end}
  end

Benchee.run(
  benchee_scenarios,
  warmup: 2,
  time: 5,
  print: [configuration: false, benchmarking: false],
  formatters: [
    {Benchee.Formatters.Console, comparison: true}
  ]
)

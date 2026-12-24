///|
fn repeated(s : String, n : Int32) -> String {
  let out = StringBuilder()
  for _ in 0..<n {
    out.write_string(s)
  }
  out.to_string()
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or(
    "literal_sequence",
  )
  let (pattern, input, substring, expected, reps) = match name {
    "literal_sequence" =>
      ("(abcdefghij){1000}", repeated("abcdefghij", 1000), false, true, 3)
    "search_miss" => ("a{1000}b", repeated("z", 6000), true, false, 12)
    "dense" => (repeated("a?", 64), repeated("a", 64), false, true, 200)
    "short_mixed" =>
      (
        "[A-Za-z ]+:", "Engineering Notes on Query Languages and Character Classification",
        true, false, 10000,
      )
    "unicode" =>
      (
        "(\\p{L}\\p{M}|🙂){2,4}", "prefix का🙂का suffix", true, true,
        10000,
      )
    _ => abort("unknown benchmark case")
  }
  let regex = try! @iregexp.compile(pattern)
  let apply = fn() {
    if substring {
      regex.search(input)
    } else {
      regex.full_match(input)
    }
  }
  if apply() != expected {
    abort("incorrect benchmark result")
  }
  let tick = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if apply() == expected {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(tick)
  if correct != reps {
    abort("incorrect result in timed loop")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us / reps.to_double()}",
  )
}

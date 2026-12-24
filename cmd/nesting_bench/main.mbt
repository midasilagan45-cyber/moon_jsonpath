///|
fn grouped(depth : Int32, center : String, tail : String) -> String {
  let b = StringBuilder()
  for _ in 0..<depth {
    b.write_char('(')
  }
  b.write_string(center)
  for _ in 0..<depth {
    b.write_string(tail)
  }
  b.to_string()
}

///|
fn repeated(s : String, count : Int32) -> String {
  let b = StringBuilder()
  for _ in 0..<count {
    b.write_string(s)
  }
  b.to_string()
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ordinary")
  let (pattern, input, reps) = match name {
    "ordinary" => ("(ab|a?c){2,4}d", "abacd", 20000)
    "moderate_groups" => (grouped(600, "🙂", ")"), "🙂", 300)
    "moderate_seq" => (grouped(300, "a", "b)"), "a" + repeated("b", 300), 200)
    "deep_groups" => (grouped(4000, "🙂", ")"), "🙂", 50)
    "deep_seq" => (grouped(4000, "a", "b)"), "a" + repeated("b", 4000), 15)
    "deep_repeat" => (grouped(4000, "a", "){1}"), "a", 50)
    "deep_alt" => (grouped(4000, "a", "|b)"), "b", 30)
    _ => abort("unrecognized nesting benchmark")
  }
  let check = fn() {
    let regex = try! @iregexp.compile(pattern)
    regex.full_match(input) && !regex.full_match("xyz")
  }
  if !check() {
    abort("unexpected regex result")
  }
  // Unlike the match-only benchmarks, this deliberately counts parsing,
  // state budget verification, compilation and two actual full matches.
  let tick = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if check() {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(tick)
  if correct != reps {
    abort("wrong result count")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us / reps.to_double()}",
  )
}

///|
fn repeated(s : String, n : Int32) -> String {
  let out = StringBuilder()
  for _ in 0..<n {
    out.write_string(s)
  }
  out.to_string()
}

///|
fn wide_class(n : Int32, reversed : Bool) -> String {
  let b = StringBuilder()
  b.write_char('[')
  for i in 0..<n {
    let j = if reversed { n - i - 1 } else { i }
    b.write_char((0xE000 + j * 2).to_char().unwrap())
  }
  b.write_string("]+")
  b.to_string()
}

///|
fn benchmark_case(name : String) -> (() -> Bool, Int32) {
  if name == "pipeline" {
    let rows : Array[Json] = []
    let expected : Array[String] = []
    let pattern = "[\\p{Lu}\\p{Ll}\\p{Lt}\\p{Lm}\\p{Lo}\\p{Mn}\\p{Mc}]+"
    for i in 0..<2000 {
      let good = i % 3 != 1
      rows.push(
        Json::object({
          "s": Json::string(if good { "𐐀漢字का" } else { "🙂𝟎" }),
          "p": Json::string(pattern),
        }),
      )
      if good {
        expected.push("$[\{i}]")
      }
    }
    let doc = Json::array(rows)
    let registry = @jp.FuncRegistry::default()
    let query = try! @jp.parse("$[?match(@.s,@.p)]", registry~)
    return (fn() { query.eval_paths(doc, registry~) == expected }, 30)
  }
  if name == "compile_zero_prefix" || name == "compile_overflow" {
    let invalid = name == "compile_overflow"
    let p = if invalid {
      "a{" + repeated("9", 100000) + "}"
    } else {
      "a{" + repeated("0", 100000) + "1}"
    }
    return (
      fn() {
        let result : Result[@iregexp.Regex, @iregexp.RegexError] = Ok(
          @iregexp.compile(p),
        ) catch {
          err => Err(err)
        }
        match result {
          Ok(re) => !invalid && re.full_match("a")
          Err(@iregexp.RegexError::InvalidQuantifier(pos, _)) =>
            invalid && pos == 1
          _ => false
        }
      },
      12,
    )
  }
  if name == "compile_wide" {
    let p = wide_class(3000, true)
    return (
      fn() {
        let re = try! @iregexp.compile(p)
        re.full_match("\u{E000}") && !re.full_match("🙂")
      },
      150,
    )
  }
  let (pattern, input, substring, expected, reps) = match name {
    "wide_class_miss" =>
      (wide_class(3000, false), repeated("🙂", 2000), true, false, 10)
    "wide_class_late_hit" =>
      (
        wide_class(3000, false),
        repeated((0xE000 + 2999 * 2).to_char().unwrap().to_string(), 2000),
        false,
        true,
        10,
      )
    "mixed_categories_miss" =>
      (
        "[\\p{Lu}\\p{Ll}\\p{Lt}\\p{Lm}\\p{Lo}\\p{Mn}\\p{Mc}\\p{Me}\\p{Nd}\\p{Nl}\\p{No}\\p{Sc}\\p{Sm}]+",
        repeated("🪿", 2000),
        true,
        false,
        20,
      )
    "dense_categories" =>
      (
        repeated("(\\p{Lu}|\\p{Ll}|\\p{Nd}|\\p{So})?", 64),
        repeated("A𐐨𝟎🙂", 16),
        false,
        true,
        200,
      )
    "unicode_run" => ("\\p{L}+", repeated("黑𐐀क", 2000), false, true, 70)
    "ascii_short" => ("[A-Za-z0-9_-]+", "moon_bit-2026", false, true, 30000)
    "literal_short" => ("abc|xyz", "xyz", false, true, 50000)
    "short_mixed" =>
      (
        "[A-Za-z ]+:", "Engineering Notes on Query Languages and Character Classification",
        true, false, 10000,
      )
    "compile_short" => ("[a-zA-Z0-9_-]+", "moon_bit-2026", false, true, 20000)
    _ => abort("unknown benchmark case")
  }
  if name == "compile_short" {
    return (
      fn() {
        let re = try! @iregexp.compile(pattern)
        re.full_match(input) == expected
      },
      reps,
    )
  }
  let regex = try! @iregexp.compile(pattern)
  (
    fn() {
      (if substring { regex.search(input) } else { regex.full_match(input) }) ==
      expected
    },
    reps,
  )
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ascii_short")
  let (check, reps) = benchmark_case(name)
  for _ in 0..<3 {
    if !check() {
      abort("wrong warmup")
    }
  }
  let tick = @bench.monotonic_clock_start()
  let mut ok = 0
  for _ in 0..<reps {
    if check() {
      ok += 1
    }
  }
  let elapsed = @bench.monotonic_clock_end(tick)
  if ok != reps {
    abort("incorrect benchmark result")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{ok} total_us=\{elapsed} us_per_query=\{elapsed / reps.to_double()}",
  )
}

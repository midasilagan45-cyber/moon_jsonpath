///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ordinary")
  let reg = @jp.FuncRegistry::default()
  reg.register("id_value", [@jp.FuncType::ValueType], @jp.FuncType::ValueType, fn(
    args,
  ) {
    args[0]
  })
  let (q, expected_segments, expected_selectors, expected_name, reps, warmups) = match
    name {
    "ordinary" => ("$.store.book[?@.price < 15].title", 4, 1, None, 30000, 4000)
    "long_name" => {
      let key = "a😀".repeat(100000)
      ("$." + key, 1, 1, Some(key), 8, 2)
    }
    "long_escaped" => {
      let key = "a😀".repeat(18000)
      ("$['" + "a\\uD83D\\uDE00".repeat(18000) + "']", 1, 1, Some(key), 8, 2)
    }
    "wide_union" => {
      let b = StringBuilder()
      b.write_string("$[")
      for i in 0..<25000 {
        if i > 0 {
          b.write_char(',')
        }
        b.write_char('0')
      }
      b.write_char(']')
      (b.to_string(), 1, 25000, None, 8, 2)
    }
    "long_segments" => ("$" + ".a".repeat(18000), 18000, 1, None, 8, 2)
    "long_value_arg" =>
      ("$[?length(@" + "[0]".repeat(16000) + ")==1]", 1, 1, None, 8, 2)
    "early_invalid" => ("$#" + "😀".repeat(300000), 0, 0, None, 20, 3)
    "late_invalid" => ("$['" + "a".repeat(200000) + "\\q']", 0, 0, None, 8, 2)
    "long_number" => ("$[" + "9".repeat(80000) + "]", 0, 0, None, 8, 2)
    "deep_function" => {
      let b = StringBuilder()
      b.write_string("$[?")
      for _ in 0..<1800 {
        b.write_string("id_value(")
      }
      b.write_char('@')
      for _ in 0..<1800 {
        b.write_char(')')
      }
      b.write_string("==1]")
      (b.to_string(), 1, 1, None, 12, 3)
    }
    _ => abort("unknown parser consumer benchmark")
  }
  let check = fn() {
    try {
      let compiled = @jp.parse(q, registry=reg)
      if expected_segments == 0 ||
        compiled.segments.length() != expected_segments {
        false
      } else {
        match compiled.segments[0] {
          @jp.Segment::Child(sels) =>
            sels.length() == expected_selectors &&
            (match expected_name {
              None => true
              Some(key) => sels[0] == @jp.Selector::Name(key)
            })
          _ => false
        }
      }
    } catch {
      @jp.JsonPathError::LexError(pos, msg) =>
        if name == "early_invalid" {
          pos == 1 && msg == "unexpected character '#'"
        } else if name == "late_invalid" {
          pos == 200003 && msg == "invalid escape sequence '\\q'"
        } else {
          name == "long_number"
        }
      @jp.JsonPathError::ParseError(_, _) => name == "long_number"
      _ => false
    }
  }
  for _ in 0..<warmups {
    if !check() {
      abort("wrong warmup parse or diagnostic")
    }
  }
  let t = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if check() {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(t)
  if correct != reps {
    abort("bad timed parse or diagnostic")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("small_int")
  let doc = Json::array([
    Json::number(0),
    Json::number(1),
    Json::number(10),
    Json::number(12.5),
    Json::number(1.1111111111111112),
  ])
  let (query, expected, base_reps, base_warmups) = match name {
    "small_int" => ("$[?@>=1 && @<=10]", ["$[1]", "$[2]", "$[4]"], 40000, 8000)
    "small_decimal" =>
      ("$[?@<=12.5 && @>0.125]", ["$[1]", "$[2]", "$[3]", "$[4]"], 40000, 8000)
    "wide_union" => {
      let b = StringBuilder()
      b.write_string("$[")
      for i in 0..<25000 {
        if i > 0 {
          b.write_char(',')
        }
        b.write_string(if i % 3 == 0 { "2" } else { "9007199254740991" })
      }
      b.write_char(']')
      (b.to_string(), Array::make(8334, "$[2]"), 12, 3)
    }
    "long_shift_equal" =>
      ("$[?@==0." + "0".repeat(99998) + "1e99999]", ["$[1]"], 24, 4)
    "long_exp_zeros" =>
      ("$[?@==1e+" + "0".repeat(120000) + "1]", ["$[2]"], 24, 4)
    "long_zero_exp" => ("$[?@==0e" + "9".repeat(120000) + "]", ["$[0]"], 24, 4)
    "long_coefficient" =>
      ("$[?@==1." + "1".repeat(50000) + "e0]", ["$[4]"], 20, 4)
    "large_invalid_index" => ("$[" + "9".repeat(100000) + "]", [], 20, 4)
    "long_underflow" =>
      ("$[?@==1e-" + "9".repeat(120000) + "]", ["$[0]"], 20, 4)
    _ => abort("unknown numeric benchmark")
  }
  let scale = if @env.get_env_var("JSONPATH_BENCH_SUSTAINED") == Some("1") {
    if name == "small_int" || name == "small_decimal" {
      10
    } else {
      3
    }
  } else {
    1
  }
  let reps = base_reps * scale
  let warmups = base_warmups * scale
  let check = fn() {
    try {
      let result = @jp.query_paths(query, doc)
      name != "large_invalid_index" && result == expected
    } catch {
      @jp.JsonPathError::ParseError(2, msg) =>
        name == "large_invalid_index" &&
        msg == "expected selector (string, integer, slice, '*', or '?')"
      _ => false
    }
  }
  for _ in 0..<warmups {
    if !check() {
      abort("bad warmup or diagnostic")
    }
  }
  let tick = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if check() {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(tick)
  if correct != reps {
    abort("incorrect timed query or diagnostic")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}

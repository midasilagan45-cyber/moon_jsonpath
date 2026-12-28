///|
// Each accepted pair contains an original compact query and a one-code-unit
// mutation. Skip repeats across the whole corpus, including unchanged edits.
// A split surrogate is intentional and must keep the general lexer's error.
test "36000 distinct field queries, including 12000 descendant filters, agree with the general parser" {
  let raw =
    #|[{"x":0,"s":"pay-x","flag":true,"v":null,"__proto__":"z","🙂":"a"},{"x":false,"s":"xx","v":"z","🙂":"\ud83d\ude42"},{"s":"x\n","x":null,"flag":null,"v":1},{"x":1.25,"s":"apple","constructor":4},{"x":"42","s":false,"flag":[]},{"s":"中","x":{"y":1234}},{"s":"a*","flag":{}},42,{},null]
  let array = @json.parse(raw)
  let object : Map[String, Json] = Map([])
  guard array is Json::Array(items) else { fail("array") }
  for i, item in items {
    object["item\{i}"] = item
  }
  let keys = [
    "x", "s", "flag", "v", "__proto__", "constructor", "🙂", "missing",
  ]
  let ops = ["==", "<", ">", "<=", ">=", "!="]
  let literals = [
    "0", "-1e-3", "1.25", "42", "null", "true", "false", "'🙂'", "'x'", "'pay-x'",
    "'x\\n'", "'\\u4e2d'", "-0",
  ]
  let regexes = [
    "'a.*'", "'x'", "'中'", "'🙂'", "'a|x'", "'[a-z]+'", "'['", "'x{1001}'", "'.*'",
    "'pay-.*'", "'^.*$'",
  ]
  let tails = ["", ".v", ".s", ".🙂", ".constructor", "  .x.y"]
  let mut seed = 60913L
  fn sample(bound : Int32) -> Int32 {
    seed = seed * 48271L % 2147483647L
    seed.to_int() % bound
  }
  fn field() -> String {
    keys[sample(keys.length())]
  }
  fn leaf() -> String {
    let left = if sample(4) == 0 { "@ ." } else { "@." }
    let s = left + field()
    match sample(5) {
      0 => s
      1 | 2 =>
        s + " " + ops[sample(6)] + " " + literals[sample(literals.length())]
      _ => {
        let fn_name = if sample(2) == 0 { "search" } else { "match" }
        fn_name + "(" + s + ", " + regexes[sample(regexes.length())] + ")"
      }
    }
  }
  let edits = [
    " ", "\n", "#", ":", "]", "[", ")", "(", "!", "?", "@", "$", "t", "'", "🙂",
    ".", "|", ",",
  ]
  let mut hits = 0
  let mut invalid = 0
  let mut total = 0
  let seen : Map[String, Bool] = Map([])
  let recursive : Map[String, Bool] = Map([])
  for i in 0..<32000 {
    if seen.length() == 24000 {
      break
    }
    let data = if i % 2 == 0 { array } else { Json::object(object) }
    let doc = if i % 3 == 0 { Json::object({ "rows": data }) } else { data }
    let start = if i % 3 == 0 { "$.rows" } else { "$" }
    let mut filter = leaf()
    let n = sample(5)
    for _ in 0..<n {
      filter = filter + " && " + leaf()
    }
    let suffix = "[?" + filter + "]" + tails[sample(tails.length())]
    let path = start + suffix
    let pos = sample(path.length())
    let changed = path[:pos].to_owned() +
      edits[sample(edits.length())] +
      path[pos + 1:].to_owned()
    if path == changed || seen.contains(path) || seen.contains(changed) {
      continue
    }
    seen[path] = true
    seen[changed] = true
    if recognizes_fields(path) {
      hits += 1
    }
    compare_field_query(path, doc)
    // Preserve both prefix variants. The extra member names keep this
    // corpus disjoint from the originals and their single-code-unit edits.
    let walk = start + ".wrapper..items" + suffix
    let nested = Json::object({
      "wrapper": Json::array([
        Json::object({ "items": data }),
        Json::object({ "more": Json::object({ "items": array }) }),
      ]),
    })
    let tree = if i % 3 == 0 {
      Json::object({ "rows": nested })
    } else {
      nested
    }
    assert_true(recognizes_fields(walk), msg=walk)
    recursive[walk] = true
    compare_field_query(walk, tree)
    let is_error = try {
      ignore(parse(changed))
      false
    } catch {
      _ => true
    }
    if is_error {
      invalid += 1
    }
    compare_field_query(changed, doc)
    total += 2
  }
  assert_eq(total, 24000)
  assert_eq(seen.length(), total)
  assert_eq(recursive.length(), 12000)
  for walk, _ in recursive {
    assert_false(seen.contains(walk), msg=walk)
  }
  assert_eq(hits, 12000)
  assert_eq(invalid, 10487)
}

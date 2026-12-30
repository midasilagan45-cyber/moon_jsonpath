///|
fn compare_runs(pattern : String, inputs : Array[String]) -> Unit raise {
  let regex = compile(pattern)
  assert_true(regex is Runs(_), msg=pattern.escape())
  let reference = compile_automaton(pattern)
  for text in inputs {
    let whole = reference.full_match(text)
    let part = reference.search(text)
    let sample = pattern.escape() + " on " + text.escape()
    assert_eq(
      regex.full_match(text),
      whole,
      msg="compiled full_match " + sample,
    )
    assert_eq(regex.search(text), part, msg="compiled search " + sample)
    assert_eq(
      full_match(pattern, text),
      whole,
      msg="direct full_match " + sample,
    )
    assert_eq(search(pattern, text), part, msg="direct search " + sample)
  }
}

///|
test "short disjoint runs agree with the Thompson engine for full and search" {
  let texts = [
    "",
    "a",
    "b",
    "c",
    "x",
    "xy",
    "ab",
    "cc",
    "z",
    "Z",
    "0",
    "01",
    "12",
    "a:one",
    "foo:bar",
    "abcd:abcd",
    "1234",
    "a1",
    "a0b",
    "aaab",
    "bbbc",
    "order-01",
    "order-99!",
    "\norder-21",
    "2026-12-31",
    "x2026-12-31y",
    "😀",
    "𠮷x",
    "🙂🙂xz",
    "汉a:标签",
    "a:foo🌐",
    "a:𠮷",
    "a:١",
    "a:０",
    "a:0",
    "X0_3",
    "Z0_000",
    ".1",
    "^^$",
    "a\r\n",
    "a".repeat(65),
    "a".repeat(64),
  ]
  for
    pattern in [
      "[a-z]{1,3}:[a-z]+", "[0-9]{4}-[0-9]{2}-[0-9]{2}", "order-[0-9]{2}", "[A-Z][0-9]_[0-9]*",
      "[a-a]", "a?", "a*", "b+", "[a-b]{1,3}c", "[0-9]{02}", "[0-9]{0,2}", "X{0,1}[a-z]+",
      "a{0,}", "a{64,}", "a{64}", "a{1,63}b", "[a-z]{0,3}:[0-9]+", "a?b", "a{2}a+",
      "^{1,2}$", "a{00,01}", "a{00064,}", "b{01,063}", "b{0001}", "a{0,64}", "a{000,}",
    ] {
    compare_runs(pattern, texts)
  }
}

///|
test "ambiguous or oversized runs retain the original parser and diagnostics" {
  for
    pattern in [
      "[a-z]+:[a-z]+", "a{0}", "[a-z]{1,3}a", "a?a", "x{0,1}[a-z]+", "a?b?", "a{64}b",
      "a{65}", "a{1000}", "[A-Z]-[a-zA-Z]", "[a-z]{2,3}[y-z]", "[a-z]*b", "[a-z]{2,4}b?b",
      "[a-z]{2,3}[Q-z]", "[^a-z]", "[a-z-]", "[--a]", "a{4,2}", "[a-z]{", "[a-z]{,}",
      "a{,1}", "a{1,,2}", "a{1,000}", "a{2", "a{1,", "a{01,65}", "a{1,2", "a{０,1}",
      "a{-1}", "a{ 1}", "a{0,0}", "[a-z]{1,,}", "a{1001}", "[z-a]", "[a-[]", "[a-\\]",
      "[a-]]", "[[a-z]", "a?+", "𠮷{2}", "a🌐+", "(a{1000}){1000}", "[a-z]{1,2}(ab|c)",
      "[a-z]\\d",
    ] {
    assert_true(run_plan(pattern) is None, msg=pattern.escape())
    let expected = try {
      ignore(compile_automaton(pattern))
      None
    } catch {
      e => Some(e)
    }
    let actual = try {
      ignore(compile(pattern))
      None
    } catch {
      e => Some(e)
    }
    assert_eq(actual, expected, msg=pattern.escape())
  }
}

///|
test "range search keeps overlapping starts and scans a long unsuccessful tail" {
  let rule = compile("[0-9]{1,3}:[A-Z]+")
  assert_true(rule is Runs(_))
  let long = "4".repeat(100000)
  assert_false(rule.search(long))
  assert_true(rule.search(long + ":OK"))
  assert_false(rule.full_match(long + ":OK"))
  assert_true(search("[a-c]{1,2}d", "aaad"))
  assert_true(search("a*", "𠮷"))
  assert_false(full_match("[a-z]+", "a🙂b"))
}

///|
test "initial literal choices try all prefixes including overlapping ones" {
  let samples = [
    "", "a", "aa", "aaa", "aba", "aabc", "abc", "aab", "aac", "ab:2", "b:30", "aa:4",
    "red-24", "blue-1", "red-xblue-9", "red-２", "red-", "🌐red-3", "ET", "GET/v1",
    "POST/v22", "PATCH/v4", "PUT/v111", "srv_12", "api_123", "api", "srv", "USD",
    "EUR", ":EUR", "USD\n", "abc\n", "🌐abc", "\u{0}A", "\u{0}B", "a-7", "a-zz",
    "dev:abc", "prod:𠮷",
  ]
  for
    pattern in [
      "(red|blue)-[0-9]+", "(GET|POST|PATCH)/v[0-9]{1,2}", "(api|srv)_[0-9]{2,}",
      "(USD|EUR)", "(ab|a)b", "(aa|a)b", "(a|aa)b", "(a|ab)[a-z]+", "(abc|a|ab)[a-c]?",
      "(abc|a|ab)[a-c]*", "(ab|a|aa|b):[0-9]+", "(a|a|ab|abc|x|xx|xxx|xxxx)c", "(dev|qa|prod):[a-z]+",
      "(\u{0}A|\u{0}B)", "(a|a)a{0,1}",
    ] {
    compare_runs(pattern, samples)
  }
  for
    pattern in [
      "()",
      "(a)",
      "(|a)",
      "(a|)",
      "(a||b)",
      "(a|b)?",
      "(a|b)*",
      "(a|b)+",
      "(a|b){1,3}",
      "(aa|(bb|c))",
      "(a|b|c|d|e|f|g|h|i)",
      "(a|𠮷)",
      "(a|b)(x|y)",
      "a(b|c)",
      "(a|b",
      "(a|b)\\p{L}+",
      "(a|b).+",
      "(ab|x)[z-a]",
      "(a|b)[A-Z]{1001}",
      "(a|b)".repeat(100),
      "(a|b)" + "d".repeat(60),
    ] {
    assert_true(run_plan(pattern) is None, msg=pattern.escape())
  }
  assert_true(full_match("(ab|a)b", "ab"))
  assert_true(full_match("(a|aa)b", "aab"))
  assert_true(full_match("(a|b|c|d|e|f|g|h)1", "h1"))
  assert_true(compile("(red|blue)-[0-9]+x") is General(_))
  assert_true(compile("service-number-prefix-[a-z]{1,3}a") is General(_))
}

///|
test "short run plans use the same language for a grid of repetitions" {
  let texts = [
    "", "a", "b", "c", "0", "aa", "a:a", "ab", "bc", "aa0", "abab", "ac", "bb", "ca",
    "ܐ", "𠮷:3", "b:🌐", "a😀a", "a\n", "a\u{0}",
  ]
  for head in ["", "(a|ab)", "(0|1|2)"] {
    for atom in ["a", "[a-b]", "[0-9]"] {
      for quant in ["?", "{1,2}", "{2}", "{0,2}"] {
        for tail in ["c", ":[a-z]+", ":[0-9]*"] {
          compare_runs(head + atom + quant + tail, texts)
        }
      }
    }
  }
}

///|
test "plan bounds count UTF-16 units, work per start and non-scalar neighbors" {
  let long = "x".repeat(59)
  compare_runs("[0-9]" + long, ["", "4" + long, "5" + long + "x", "z6" + long])
  assert_true(run_plan("[0-9]" + long + "x") is None)
  compare_runs("a{0,63}b{1,64}", [
    "",
    "b",
    "a".repeat(63) + "b".repeat(64),
    "a".repeat(64) + "bb",
    "b".repeat(65),
  ])
  assert_true(run_plan("a{0,64}b") is None)
  for unit in [0xD83D, 0xDE42] {
    let isolated = String::from_array([unit.unsafe_to_char()])
    let texts = [
      isolated,
      isolated + "a1",
      "a1" + isolated,
      "a" + isolated + "1",
    ]
    compare_runs("[a-z][0-9]+", texts)
    compare_runs("(a|b)[0-9]+", texts)
    for
      pattern in [
        isolated + "[a-z]",
        "(a|" + isolated + ")[a-z]",
        "[a-z]" + isolated,
      ] {
      assert_true(run_plan(pattern) is None)
    }
  }
}

///|
test "ASCII role boundaries agree with the independent NFA" {
  let mut accepted = 0
  for code in 0..<128 {
    let c = code.unsafe_to_char().to_string()
    for
      pattern in [
        c + "{2}",
        "(x|" + c + ")y",
        "[" + c + "-" + c + "]+",
        "[a-z]{0,2}" + c,
        "a{" + c + "}",
      ] {
      if run_plan(pattern) is Some(_) {
        accepted += 1
        compare_runs(pattern, [
          "",
          c,
          c + c,
          "a",
          "xy",
          c + "y",
          "abc" + c,
          "𠮷" + c,
          c + "\r\n",
          "a".repeat(9),
        ])
      }
    }
  }
  assert_true(accepted > 400)
  assert_true(compile("policyScopeLongLiteral000[0-9]{2,4}:[a-z]+") is Runs(_))
  assert_true(compile("(policyScopeLongLiteral001|alt)-[0-9]+") is Runs(_))
}

///|
test "accepted run plans and the NFA agree across a grid of ASCII boundaries" {
  let mut seen = 0
  let mut recognized = 0
  let texts = [
    "",
    "0",
    "a",
    "b",
    "z",
    ":",
    "x",
    "y",
    "1",
    "abc",
    "a:a",
    "00",
    "99",
    "a7",
    "b3",
    "b:2",
    "bb0",
    "aaX",
    "aaab",
    "ab",
    "aab",
    "aab1",
    "aaa0",
    "abab3",
    "xaba",
    "xxy",
    "\u{0}a",
    "X",
    "X1a",
    "12b",
    "\n",
    "🌐a",
    "a🌐",
    "字",
    "a:1",
    "a:b",
    "z3:b",
    "abba3",
    "xx:abcd",
    "x:aa",
    "a\rb",
    "abb9",
    "a".repeat(65),
    "b".repeat(65),
  ]
  for
    head in [
      "",
      "(a|b)",
      "(x|xy|xxy)",
      "(a|aa|aaa)",
      "(ab|a|bb)",
      "(0|1|2|3|4|5|6|7)",
      "🙂",
      "go-",
      "x".repeat(54),
    ] {
    for
      first in [
        "a", "[a-z]", "[0-9]", "[0-a]", "[!-~]", "[b-b]", "0", "x", "^", "$", "\u{0}",
        "[_-z]",
      ] {
      for
        q in [
          "", "?", "*", "+", "{1}", "{2}", "{0,1}", "{1,3}", "{2,}", "{00,02}", "{62,64}",
          "{0}", "{1,0}",
        ] {
        for
          suffix in [
            "", "b", "bb", "[0-9]+", "a", "X", "[a-b]", ":[a-z]+", "a{1}", "a?b",
            "0[0-9]", "1?", "x*", "y{2,4}", "(x|y)", "\\p{L}+",
          ] {
          let pattern = head + first + q + suffix
          seen += 1
          if run_plan(pattern) is Some(plan) {
            recognized += 1
            let oracle = compile_automaton(pattern)
            let mode = Regex::Runs(plan)
            for input in texts {
              let ok = mode.full_match(input) == oracle.full_match(input)
              let find = mode.search(input) == oracle.search(input)
              if !ok {
                fail("full_match " + pattern.escape() + " on " + input.escape())
              }
              if !find {
                fail("search " + pattern.escape() + " on " + input.escape())
              }
            }
          }
        }
      }
    }
  }
  // Require broad coverage even if the recognizer is changed later.
  assert_eq(seen, 22464)
  assert_true(recognized >= 7064)
  assert_eq(texts.length(), 44)
}

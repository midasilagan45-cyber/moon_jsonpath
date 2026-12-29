///|
fn require_automaton(pattern : String) -> Automaton raise RegexError {
  guard compile(pattern) is General(nfa) else { abort("expected Thompson NFA") }
  nfa
}

///|
test "expanded state budget includes all literal copies exactly" {
  let compiled = require_automaton("(a{100}){1000}")
  assert_eq(compiled.states.length(), 200000)
  let rejected = try {
    ignore(compile("(a{101}){1000}"))
    false
  } catch {
    RegexError::InvalidQuantifier(_, message) =>
      message.has_prefix("implementation resource limit:")
    _ => false
  }
  assert_true(rejected)
}

///|
test "expanded budget accounts for alternation and optional and unbounded tails" {
  // Two 2-state literals, one split and one join = 6 states per branch.
  // Three copies, of which two add split/end = 6*3+2*2 = 22.
  assert_eq(require_automaton("(a|b){1,3}").states.length(), 22)
  assert_eq(require_automaton("(a|b){2,}").states.length(), 20)
  assert_eq(require_automaton("((a{1000}){1000}){0}").states.length(), 1)
}

///|
test "individual count resource limit has a distinct diagnostic" {
  let limited = try {
    ignore(parse("a{1001}"))
    false
  } catch {
    RegexError::InvalidQuantifier(_, message) =>
      message.has_prefix("implementation resource limit:")
    _ => false
  }
  let malformed = try {
    ignore(parse("a{9,2}"))
    false
  } catch {
    RegexError::InvalidQuantifier(_, message) =>
      !message.has_prefix("implementation resource limit:")
    _ => false
  }
  assert_true(limited)
  assert_true(malformed)
}

///|
test "epoch overflow clears prior marks before reusing generation one" {
  let scratch = MatchScratch::new(3)
  scratch.epoch = 0x7fffffff
  scratch.seen_epoch[0] = 1
  scratch.seen_epoch[1] = 0x7fffffff
  scratch.advance()
  assert_eq(scratch.epoch, 1)
  assert_eq(scratch.seen_epoch, [0, 0, 0])
  scratch.advance()
  assert_eq(scratch.epoch, 2)
}

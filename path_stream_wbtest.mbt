///|
test "path stream admission protects shallow dense direct loops and callbacks" {
  for
    q in ["$", "$[*]", "$[*][*]", "$[*][::-1]", "$.a.b[*][*]", "$[?@.hit].hit"] {
    assert_false(path_stream_eligible(parse(q).segments), msg=q)
  }
  for q in ["$.items[1].hit", "$[*].hit", "$..*[*]", "$..[0,-1]..hit"] {
    assert_true(path_stream_eligible(parse(q).segments), msg=q)
  }
  assert_false(path_stream_argument_eligible(parse("$.rows[*].hit").segments))
  assert_true(path_stream_argument_eligible(parse("$..*.hit").segments))
  assert_false(path_stream_argument_eligible(parse("$[?@.hit].hit").segments))
  let long_fanout = "$.a.b.c.d.e.f.g.h[*]"
  assert_true(path_stream_eligible(parse(long_fanout).segments))
}

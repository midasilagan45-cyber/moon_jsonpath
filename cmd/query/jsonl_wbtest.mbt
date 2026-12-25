///|
fn batch_options(query : String, mode : String) -> Options {
  test_options(["--query", query, "--mode", mode, "--json", "", "--jsonl"])
}

///|
fn collect_lines(
  opts : Options,
  data : Bytes,
  chunk_size : Int32,
) -> (Array[Json], CliError?) {
  let rows : Array[Json] = []
  guard LineBatch::new(opts) is Ok(batch) else { abort("query") }
  let mut off = 0
  while off < data.length() {
    let end = if data.length() - off < chunk_size {
      data.length()
    } else {
      off + chunk_size
    }
    let chunk = data[off:end]
    let mut pos = 0
    while pos < chunk.length() {
      match batch.consume(chunk, pos) {
        Err(e) => return (rows, Some(e))
        Ok((next, row)) => {
          guard next > pos else { abort("cursor did not advance") }
          pos = next
          if row is Some(value) {
            rows.push(value)
          }
        }
      }
    }
    off = end
  }
  match batch.finish() {
    Err(e) => (rows, Some(e))
    Ok(row) => {
      if row is Some(value) {
        rows.push(value)
      }
      (rows, None)
    }
  }
}

///|
test "JSON Lines options are additive, incompatible modes explicit" {
  assert_true(batch_options("$", "values").jsonl)
  assert_false(test_options(["--query", "$", "--json", "null"]).jsonl)
  for
    args in [
      ["--query", "$", "--jsonl", "--json", "null", "--jsonl"],
      ["--query", "$", "--jsonl", "--json", "null", "--pretty"],
      ["--query", "$", "--jsonl", "--mode", "check"],
    ] {
    test_cli_error(parse_cli(args[:]), 2)
  }
}

///|
test "JSON Lines framing preserves CRLF, escaped newline, root position, Unicode and scalar records at every chunk width" {
  let data = @utf8.encode(
    "{\"k\":\"工🙂\\n作\"}\r\n{\"k\":null}\nnull\n{\"k\":42}",
  )
  let expected = @json.parse(
    "[{\"line\":1,\"result\":{\"found\":true,\"value\":\"工🙂\\n作\"}},{\"line\":2,\"result\":{\"found\":true,\"value\":null}},{\"line\":3,\"result\":{\"found\":false}},{\"line\":4,\"result\":{\"found\":true,\"value\":42}}]",
  )
  for size in 1..<=data.length() {
    let (rows, err) = collect_lines(batch_options("$.k", "first"), data, size)
    assert_true(err is None)
    assert_eq(Json::array(rows), expected)
  }
}

///|
test "JSON Lines stops only at first malformed record and preserves prior output and physical positions" {
  for
    raw in [
      "null\n \t\r\ntrue", "null\n{\"private\":1,\"private\":2}\ntrue", "null\n\uFEFFtrue\nfalse",
      "null\n{\"broken\":}\ntrue",
    ] {
    let data = @utf8.encode(raw)
    for size in 1..<=data.length() {
      let (rows, err) = collect_lines(batch_options("$", "exists"), data, size)
      assert_eq(
        Json::array(rows),
        @json.parse("[{\"line\":1,\"result\":true}]"),
      )
      guard err is Some(error) else { fail("expected error") }
      assert_eq(error.code, 4)
      assert_true(error.payload.stringify().contains("\"line\":2"))
      assert_false(error.payload.stringify().contains("private"))
    }
  }
}

///|
test "JSON Lines handles invalid UTF-8 and empty input distinct from an empty record" {
  let (rows, err) = collect_lines(batch_options("$", "values"), b"", 1)
  assert_true(rows.is_empty())
  assert_true(err is None)
  let (one, wrong) = collect_lines(
    batch_options("$", "values"),
    b"true\n\"\xff\"\nfalse",
    1,
  )
  assert_eq(Json::array(one), @json.parse("[{\"line\":1,\"result\":[true]}]"))
  guard wrong is Some(e) else { fail("expected encoding error") }
  assert_eq(e.code, 3)
  assert_true(e.payload.stringify().contains("\"line\":2"))
  assert_true(e.payload.stringify().contains("invalid_utf8"))
  let (empty, blank) = collect_lines(batch_options("$", "values"), b"\n", 1)
  assert_true(empty.is_empty())
  assert_true(blank is Some(_))
}

///|
test "limit counts LF and does not emit a syntactically valid truncated last value" {
  let opts = batch_options("$", "values")
  guard LineBatch::new(opts) is Ok(batch) else { fail("query") }
  // Test the same remaining-byte logic without allocating 16 MiB inside a unit test.
  batch.bytes_seen = MAX_INPUT_BYTES - 5
  guard batch.consume(b"true\nfalse", 0) is Ok((next, Some(row))) else {
    fail("exact boundary")
  }
  assert_eq(next, 5)
  assert_eq(row, @json.parse("{\"line\":1,\"result\":[true]}"))
  guard batch.consume(b"true\nfalse", next) is Err(e) else {
    fail("must not exceed cap")
  }
  assert_eq(e.code, 3)
  assert_true(e.payload.stringify().contains("\"line\":2"))
  guard LineBatch::new(opts) is Ok(truncated) else { fail("query") }
  truncated.bytes_seen = MAX_INPUT_BYTES - 4
  guard truncated.consume(b"true", 0) is Ok((4, None)) else { fail("no LF") }
  guard truncated.consume(b"\n", 0) is Err(error) else {
    fail("must not emit prefix")
  }
  assert_eq(error.code, 3)
}

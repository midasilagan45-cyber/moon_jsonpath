///|
// One plan per input stream. A record can emit any number of matches,
// including none. Other modes emit a single envelope with the line number.
priv enum BatchQuery {
  Wrapped(@jp.Query, @jp.FuncRegistry, Mode)
  MatchesOnly(@jp.PreparedValueQuery)
}

///|
priv struct LineBatch {
  query : BatchQuery
  pending : @buffer.Buffer
  mut line : Int32
  mut bytes_seen : Int32
}

///|
fn LineBatch::new(opts : Options) -> Result[LineBatch, CliError] {
  let query : BatchQuery = if opts.mode is Mode::Matches {
    let plan = @jp.prepare_values(opts.query) catch {
      e => return Err(query_error(e))
    }
    MatchesOnly(plan)
  } else {
    let registry = @jp.FuncRegistry::default()
    let compiled = @jp.parse(opts.query, registry~) catch {
      e => return Err(query_error(e))
    }
    Wrapped(compiled, registry, opts.mode)
  }
  Ok({ query, pending: @buffer.Buffer(capacity=4096), line: 1, bytes_seen: 0, })
}

///|
fn at_record_line(error : CliError, line : Int32) -> CliError {
  // A per-record parse has at most one LF-delimited physical line. Replace
  // its local line coordinate with the source record's 1-based number.
  if error.payload is Json::Object(outer) &&
    outer.get("error") is Some(Json::Object(detail)) {
    detail["line"] = Json::number(line.to_double())
  }
  error
}

///|
#cfg(not(target="wasm-gc"))
fn output_write_error(line : Int32?) -> CliError {
  match line {
    Some(n) =>
      at_record_line(
        input_error("output_write", "could not write JSON Lines result"),
        n,
      )
    None => input_error("output_write", "could not write command output")
  }
}

///|
fn LineBatch::evaluate(
  self : LineBatch,
  record : BytesView,
) -> Result[Array[Json], CliError] {
  // Preserve a leading BOM during UTF-8 decoding so JSON Lines can reject
  // it on ANY line. Do not accidentally strip a BOM on every record.
  let raw = @utf8.decode(record, ignore_bom=false) catch {
    _ =>
      return Err(
        at_record_line(
          input_error("invalid_utf8", "JSON Lines record is not valid UTF-8"),
          self.line,
        ),
      )
  }
  if raw.has_prefix("\uFEFF") {
    return Err(
      at_record_line(
        make_error(
          4, "invalid_json", "JSON Lines records must not start with a byte order mark",
        ),
        self.line,
      ),
    )
  }
  let doc = match parse_cli_document(raw[:]) {
    Err(e) => return Err(at_record_line(e, self.line))
    Ok(doc) => doc
  }
  let output = match self.query {
    MatchesOnly(plan) => plan.eval_values(doc)
    Wrapped(compiled, registry, mode) => {
      let result = evaluate_document(mode, compiled, registry, doc)
      [
        Json::object({
          "line": Json::number(self.line.to_double()),
          "result": result,
        }),
      ]
    }
  }
  self.line += 1
  Ok(output)
}

///|
fn LineBatch::complete(
  self : LineBatch,
  part : BytesView,
) -> Result[Array[Json], CliError] {
  if self.pending.is_empty() {
    return self.evaluate(part)
  }
  self.pending.write_bytesview(part)
  let record = self.pending.to_bytes()
  self.pending.reset()
  self.evaluate(record)
}

///|
fn LineBatch::consume(
  self : LineBatch,
  chunk : BytesView,
  start : Int32,
) -> Result[(Int32, Array[Json]?), CliError] {
  let available = chunk.length() - start
  let allowance = MAX_INPUT_BYTES - self.bytes_seen
  let take = if available < allowance { available } else { allowance }
  let part = chunk[start:start + take]
  if part.find(b"\n") is Some(i) {
    // The LF counts toward the same total input budget as every other byte.
    self.bytes_seen += i + 1
    match self.complete(part[:i]) {
      Ok(row) => Ok((start + i + 1, Some(row)))
      Err(e) => Err(e)
    }
  } else if take < available {
    // The current unterminated record is incomplete at the cap: never
    // produce a valid-looking result from a truncated record.
    Err(at_record_line(limit_error(), self.line))
  } else {
    self.bytes_seen += take
    self.pending.write_bytesview(part)
    Ok((start + take, None))
  }
}

///|
fn LineBatch::finish(self : LineBatch) -> Result[Array[Json]?, CliError] {
  if self.pending.is_empty() {
    // Empty source or final LF: no invented blank record.
    return Ok(None)
  }
  match self.evaluate(self.pending.to_bytes()) {
    Ok(row) => Ok(Some(row))
    Err(e) => Err(e)
  }
}

///|
fn inline_batch_bytes(raw : String) -> Result[Bytes, CliError] {
  // Inline argv has already been materialized by the host. Use the
  // existing preflight byte cap; file/stdin use incremental accounting.
  if raw.length() > MAX_INPUT_BYTES {
    return Err(at_record_line(limit_error(), 1))
  }
  let data = @utf8.encode(raw)
  if data.length() > MAX_INPUT_BYTES {
    return Err(at_record_line(limit_error(), 1))
  }
  Ok(data)
}

///|
#cfg(target="wasm-gc")
fn inline_batch(opts : Options, raw : String) -> Result[Unit, CliError] {
  let data = match inline_batch_bytes(raw) {
    Err(e) => return Err(e)
    Ok(data) => data
  }
  let batch = match LineBatch::new(opts) {
    Err(e) => return Err(e)
    Ok(batch) => batch
  }
  let mut offset = 0
  while offset < data.length() {
    match batch.consume(data[:], offset) {
      Err(e) => return Err(e)
      Ok((next, row)) => {
        offset = next
        if row is Some(value) {
          for item in value {
            println(item.stringify())
          }
        }
      }
    }
  }
  match batch.finish() {
    Err(e) => Err(e)
    Ok(Some(value)) => {
      for item in value {
        println(item.stringify())
      }
      Ok(())
    }
    Ok(None) => Ok(())
  }
}

///|
async fn[R : @io.BinaryReader] read_data(
  reader : R,
) -> Result[String, CliError] {
  let buffer = @buffer.Buffer(capacity=4096)
  try {
    while true {
      match reader.read() {
        None => break
        Some(chunk) => {
          if chunk.length() > MAX_INPUT_BYTES - buffer.length() {
            return Err(limit_error())
          }
          buffer.write_bytesview(chunk)
        }
      }
    }
  } catch {
    _ => return Err(input_error("input_read", "could not read JSON input"))
  }
  Ok(@utf8.decode(buffer.to_bytes())) catch {
    _ => Err(input_error("invalid_utf8", "JSON input is not valid UTF-8"))
  }
}

///|
async fn load_data(source : InputSource) -> Result[String, CliError] {
  match source {
    Inline(raw) => inline_data(raw)
    Stdin => read_data(@stdio.stdin)
    File(path) =>
      try {
        let file = @fs.open(path, mode=ReadOnly)
        defer file.close()
        read_data(file)
      } catch {
        _ =>
          Err(input_error("input_read", "could not open JSON file for reading"))
      }
    NoInput => Err(usage_error("JSON input is required"))
  }
}

///|
async fn main {
  @async.with_task_group(async fn(_) {
    match parse_cli(runtime_args()) {
      Err(error) => render_error(error)
      Ok(Help) => println(help_text())
      Ok(Run(opts)) =>
        if opts.mode is Mode::Check {
          render_result(check_query(opts.query), opts.pretty)
        } else if opts.jsonl {
          if run_batch_io(opts) is Err(e) {
            render_batch_error(e)
          }
        } else {
          match load_data(opts.source) {
            Err(error) => render_error(error)
            Ok(data) => render_result(query_document(opts, data), opts.pretty)
          }
        }
    }
  })
}

///|
async fn write_batch_row(
  batch : LineBatch,
  row : Json,
) -> Result[Unit, CliError] {
  // Use the async output writer, not buffered println, so a consumer can
  // observe the completed record while stdin is still open.
  try {
    @stdio.stdout.text.write(row.stringify() + "\n")
    Ok(())
  } catch {
    _ =>
      Err(
        at_record_line(
          input_error("output_write", "could not write JSON Lines result"),
          batch.line - 1,
        ),
      )
  }
}

///|
async fn[R : @io.BinaryReader] stream_batch(
  batch : LineBatch,
  reader : R,
) -> Result[Unit, CliError] {
  while true {
    let block = reader.read() catch {
      _ =>
        return Err(
          at_record_line(
            input_error("input_read", "could not read JSON Lines input"),
            batch.line,
          ),
        )
    }
    guard block is Some(chunk) else { break }
    let mut offset = 0
    while offset < chunk.length() {
      match batch.consume(chunk[:], offset) {
        Err(e) => return Err(e)
        Ok((next, row)) => {
          offset = next
          if row is Some(value) {
            if write_batch_row(batch, value) is Err(e) {
              return Err(e)
            }
          }
        }
      }
    }
  }
  match batch.finish() {
    Err(e) => Err(e)
    Ok(Some(row)) => write_batch_row(batch, row)
    Ok(None) => Ok(())
  }
}

///|
async fn run_batch_io(opts : Options) -> Result[Unit, CliError] {
  match opts.source {
    Inline(raw) => inline_batch(opts, raw)
    NoInput => Err(usage_error("JSON input is required"))
    source => {
      let batch = match LineBatch::new(opts) {
        Err(e) => return Err(e)
        Ok(batch) => batch
      }
      match source {
        Stdin => stream_batch(batch, @stdio.stdin)
        File(path) =>
          try {
            let file = @fs.open(path, mode=ReadOnly)
            defer file.close()
            stream_batch(batch, file)
          } catch {
            _ =>
              Err(
                at_record_line(
                  input_error(
                    "input_read", "could not open JSON Lines file for reading",
                  ),
                  batch.line,
                ),
              )
          }
        _ => abort("internal input source")
      }
    }
  }
}

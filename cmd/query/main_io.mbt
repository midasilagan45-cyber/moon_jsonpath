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
        } else {
          match load_data(opts.source) {
            Err(error) => render_error(error)
            Ok(data) => render_result(query_document(opts, data), opts.pretty)
          }
        }
    }
  })
}

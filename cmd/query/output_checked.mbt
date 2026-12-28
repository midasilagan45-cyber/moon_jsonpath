///|
#cfg(any(target="native", target="wasm"))
async fn write_checked_line(
  text : String,
  line : Int32?,
) -> Result[Unit, CliError] {
  // Await the existing checked async writer. println may ignore a failed
  // write or trap on these hosts, falsely reporting a delivered result.
  try {
    @stdio.stdout.text.write(text + "\n")
    Ok(())
  } catch {
    _ => Err(output_write_error(line))
  }
}

///|
async fn write_checked_result(
  result : Result[Json, CliError],
  pretty : Bool,
) -> Result[Unit, CliError] {
  match result {
    Err(error) => Err(error)
    Ok(value) =>
      write_checked_line(
        if pretty {
          value.stringify(indent=2)
        } else {
          value.stringify()
        },
        None,
      )
  }
}

///|
async fn write_batch_row(
  batch : LineBatch,
  values : Array[Json],
) -> Result[Unit, CliError] {
  for value in values {
    if write_checked_line(value.stringify(), Some(batch.line - 1)) is Err(error) {
      return Err(error)
    }
  }
  Ok(())
}

///|
async fn checked_inline_batch(
  opts : Options,
  raw : String,
) -> Result[Unit, CliError] {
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
          if write_batch_row(batch, value) is Err(e) {
            return Err(e)
          }
        }
      }
    }
  }
  match batch.finish() {
    Err(e) => Err(e)
    Ok(Some(value)) => write_batch_row(batch, value)
    Ok(None) => Ok(())
  }
}

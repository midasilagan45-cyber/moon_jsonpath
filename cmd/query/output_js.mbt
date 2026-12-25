///|
extern "js" fn node_stdout_write(text : String, done : (Bool) -> Unit) -> Unit =
  #| (text, done) => {
  #|   // This is the documented Node CLI host. Await the actual Writable
  #|   // write callback before requesting a new row. Schedule the MoonBit
  #|   // continuation in a microtask even if a host callback is synchronous.
  #|   let settled = false;
  #|   const finish = (ok) => {
  #|     if (!settled) { settled = true; queueMicrotask(() => done(ok)); }
  #|   };
  #|   let stream;
  #|   const onError = () => finish(false);
  #|   try {
  #|     stream = process.stdout;
  #|     if (stream.destroyed || stream.writableEnded) { finish(false); return; }
  #|     stream.once('error', onError);
  #|     stream.write(text, 'utf8', (error) => {
  #|       if (error) {
  #|         // A failed write callback may precede the 'error' event. Leave
  #|         // the one-shot handler installed; no next write is requested.
  #|         finish(false);
  #|       } else {
  #|         stream.removeListener('error', onError);
  #|         finish(true);
  #|       }
  #|     });
  #|   } catch (_) {
  #|     if (stream) { stream.removeListener('error', onError); }
  #|     finish(false);
  #|   }
  #| }

///|
fn write_js_line(text : String, line : Int32?, on_success : () -> Unit) -> Unit {
  node_stdout_write(text + "\n", fn(ok) {
    if ok {
      on_success()
    } else {
      render_batch_error(output_write_error(line))
    }
  })
}

///|
fn write_js_result(result : Result[Json, CliError], pretty : Bool) -> Unit {
  match result {
    Err(error) => render_batch_error(error)
    Ok(value) =>
      write_js_line(
        if pretty {
          value.stringify(indent=2)
        } else {
          value.stringify()
        },
        None,
        fn() { () },
      )
  }
}

///|
priv struct JsBatchOutput {
  batch : LineBatch
  data : Bytes
  mut offset : Int32
}

///|
// At most one row is sent to Node's stdout at a time. The next input row
// is not parsed until the previous callback has confirmed delivery.
fn JsBatchOutput::advance(self : JsBatchOutput) -> Unit {
  while self.offset < self.data.length() {
    match self.batch.consume(self.data[:], self.offset) {
      Err(e) => {
        render_batch_error(e)
        return
      }
      Ok((next, row)) => {
        self.offset = next
        if row is Some(value) {
          write_js_line(value.stringify(), Some(self.batch.line - 1), fn() {
            self.advance()
          })
          return
        }
      }
    }
  }
  match self.batch.finish() {
    Err(e) => render_batch_error(e)
    Ok(Some(value)) =>
      write_js_line(value.stringify(), Some(self.batch.line - 1), fn() { () })
    Ok(None) => ()
  }
}

///|
fn js_inline_batch(opts : Options, raw : String) -> Unit {
  let data = match inline_batch_bytes(raw) {
    Err(e) => {
      render_batch_error(e)
      return
    }
    Ok(data) => data
  }
  let batch = match LineBatch::new(opts) {
    Err(e) => {
      render_batch_error(e)
      return
    }
    Ok(batch) => batch
  }
  let output : JsBatchOutput = { batch, data, offset: 0, }
  output.advance()
}

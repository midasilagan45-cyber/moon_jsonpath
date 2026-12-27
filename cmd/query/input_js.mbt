///|
// Node-only CLI boundary: never open a path for writing, never read ahead
// past one bounded chunk while an earlier JSONL result awaits stdout.
extern "js" fn node_open_read(path : String, done : (Int32) -> Unit) -> Unit =
  #| (path, done) => {
  #|   const finish = (fd) => queueMicrotask(() => done(fd));
  #|   import("node:fs").then(fs => {
  #|     try { fs.open(path, "r", (err, fd) => finish(err ? -1 : fd)); }
  #|     catch (_) { finish(-1); }
  #|   }, () => finish(-1));
  #| }

///|
extern "js" fn node_read_chunk(
  fd : Int32,
  done : (Int32, Bytes) -> Unit,
) -> Unit =
  #| (fd, done) => {
  #|   const finish = (n, bytes) => queueMicrotask(() => done(n, bytes));
  #|   import("node:fs").then(fs => {
  #|     try {
  #|       const buf = new Uint8Array(65536);
  #|       fs.read(fd, buf, 0, buf.length, null, (err, n) => {
  #|         if (err) finish(-1, new Uint8Array(0));
  #|         else finish(n, buf.slice(0,n));
  #|       });
  #|     } catch (_) { finish(-1, new Uint8Array(0)); }
  #|   }, () => finish(-1, new Uint8Array(0)));
  #| }

///|
extern "js" fn node_close_read(fd : Int32) -> Unit =
  #| (fd) => {
  #|   import("node:fs").then(fs => {
  #|     try { fs.close(fd, () => {}); } catch (_) {}
  #|   }, () => {});
  #| }

///|
priv struct JsInput {
  fd : Int32
  owned : Bool
}

///|
fn JsInput::close(self : JsInput) -> Unit {
  if self.owned {
    node_close_read(self.fd)
  }
}

///|
fn open_js_input(
  source : InputSource,
  done : (Result[JsInput, CliError]) -> Unit,
) -> Unit {
  match source {
    Stdin => done(Ok({ fd: 0, owned: false, }))
    File(path) =>
      node_open_read(path, fn(fd) {
        if fd < 0 {
          done(
            Err(
              input_error("input_read", "could not open JSON file for reading"),
            ),
          )
        } else {
          done(Ok({ fd, owned: true, }))
        }
      })
    _ => done(Err(usage_error("JSON input is required")))
  }
}

///|
fn read_js_document(
  reader : JsInput,
  buffer : @buffer.Buffer,
  opts : Options,
) -> Unit {
  node_read_chunk(reader.fd, fn(n, data) {
    if n < 0 {
      reader.close()
      render_batch_error(input_error("input_read", "could not read JSON input"))
    } else if n == 0 {
      reader.close()
      let decoded : Result[String, CliError] = Ok(
        @utf8.decode(buffer.to_bytes()),
      ) catch {
        _ => Err(input_error("invalid_utf8", "JSON input is not valid UTF-8"))
      }
      match decoded {
        Err(e) => render_batch_error(e)
        Ok(raw) => write_js_result(query_document(opts, raw), opts.pretty)
      }
    } else if n > MAX_INPUT_BYTES - buffer.length() {
      reader.close()
      render_batch_error(limit_error())
    } else {
      buffer.write_bytesview(data[:])
      read_js_document(reader, buffer, opts)
    }
  })
}

///|
priv struct JsInputBatch {
  reader : JsInput
  batch : LineBatch
  mut data : Bytes
  mut offset : Int32
}

///|
fn JsInputBatch::fail(self : JsInputBatch, e : CliError) -> Unit {
  self.reader.close()
  render_batch_error(e)
}

///|
fn JsInputBatch::advance(self : JsInputBatch) -> Unit {
  while self.offset < self.data.length() {
    match self.batch.consume(self.data[:], self.offset) {
      Err(e) => {
        self.fail(e)
        return
      }
      Ok((next, row)) => {
        self.offset = next
        if row is Some(value) {
          node_stdout_write(value.stringify() + "\n", fn(ok) {
            if ok {
              self.advance()
            } else {
              self.fail(output_write_error(Some(self.batch.line - 1)))
            }
          })
          return
        }
      }
    }
  }
  node_read_chunk(self.reader.fd, fn(n, data) {
    if n < 0 {
      self.fail(
        at_record_line(
          input_error("input_read", "could not read JSON Lines input"),
          self.batch.line,
        ),
      )
    } else if n == 0 {
      self.reader.close()
      match self.batch.finish() {
        Err(e) => render_batch_error(e)
        Ok(None) => ()
        Ok(Some(value)) =>
          write_js_line(value.stringify(), Some(self.batch.line - 1), fn() {
            ()
          })
      }
    } else {
      self.data = data
      self.offset = 0
      self.advance()
    }
  })
}

///|
fn run_js_io(opts : Options) -> Unit {
  if opts.jsonl {
    let batch = match LineBatch::new(opts) {
      Err(e) => {
        render_batch_error(e)
        return
      }
      Ok(batch) => batch
    }
    open_js_input(opts.source, fn(result) {
      match result {
        Err(e) => render_batch_error(at_record_line(e, batch.line))
        Ok(reader) => {
          let state : JsInputBatch = { reader, batch, data: b"", offset: 0, }
          state.advance()
        }
      }
    })
  } else {
    open_js_input(opts.source, fn(result) {
      match result {
        Err(e) => render_batch_error(e)
        Ok(reader) =>
          read_js_document(reader, @buffer.Buffer(capacity=4096), opts)
      }
    })
  }
}

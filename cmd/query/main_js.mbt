///|
fn main {
  match parse_cli(runtime_args()) {
    // On Node, exitCode (rather than process.exit) lets diagnostics drain.
    Err(error) => render_batch_error(error)
    Ok(Help) => write_js_line(help_text(), None, fn() { () })
    Ok(Run(opts)) =>
      if opts.mode is Mode::Check {
        write_js_result(check_query(opts.query), opts.pretty)
      } else {
        match opts.source {
          Inline(raw) if opts.jsonl => js_inline_batch(opts, raw)
          Inline(raw) =>
            match inline_data(raw) {
              Err(error) => render_batch_error(error)
              Ok(data) =>
                write_js_result(query_document(opts, data), opts.pretty)
            }
          File(_) | Stdin => run_js_io(opts)
          NoInput => render_batch_error(usage_error("JSON input is required"))
        }
      }
  }
}

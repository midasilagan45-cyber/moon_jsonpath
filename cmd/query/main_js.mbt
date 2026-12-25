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
          File(path) => {
            ignore(path)
            render_batch_error(
              input_error(
                "unsupported_input", "this target supports --json only; use --target native or --target wasm for --file/--stdin",
              ),
            )
          }
          Stdin =>
            render_batch_error(
              input_error(
                "unsupported_input", "this target supports --json only; use --target native or --target wasm for --file/--stdin",
              ),
            )
          NoInput => render_batch_error(usage_error("JSON input is required"))
        }
      }
  }
}

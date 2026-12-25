///|
fn main {
  match parse_cli(runtime_args()) {
    Err(error) => render_error(error)
    Ok(Help) => println(help_text())
    Ok(Run(opts)) =>
      if opts.mode is Mode::Check {
        render_result(check_query(opts.query), opts.pretty)
      } else {
        match opts.source {
          Inline(raw) if opts.jsonl =>
            if inline_batch(opts, raw) is Err(e) {
              render_batch_error(e)
            }
          Inline(raw) =>
            match inline_data(raw) {
              Err(error) => render_error(error)
              Ok(data) => render_result(query_document(opts, data), opts.pretty)
            }
          File(path) => {
            ignore(path)
            render_error(
              input_error(
                "unsupported_input", "this target supports --json only; use --target native or --target wasm for --file/--stdin",
              ),
            )
          }
          Stdin =>
            render_error(
              input_error(
                "unsupported_input", "this target supports --json only; use --target native or --target wasm for --file/--stdin",
              ),
            )
          NoInput => render_error(usage_error("JSON input is required"))
        }
      }
  }
}

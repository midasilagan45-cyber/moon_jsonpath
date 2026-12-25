///|
// Node's process.exit (used by the SDK) can truncate pending pipe writes.
// Returning from main with exitCode preserves prior successfully emitted
// records and the nonzero exit status. Checked JS output also uses it for
// every diagnostic, so a failed write never reports success.
#cfg(target="js")
extern "js" fn set_batch_exit_code(code : Int32) =
  #| (code) => { process.exitCode = code; }

///|
#cfg(target="js")
fn render_batch_error(error : CliError) -> Unit {
  eprintln(error.payload.stringify())
  set_batch_exit_code(error.code)
}

///|
#cfg(not(target="js"))
fn render_batch_error(error : CliError) -> Unit {
  render_error(error)
}

///|
// Compile once. A full match starts at the beginning and consumes the
// entire service name. Search also finds the pattern inside a longer name.
fn main {
  let service = @re.compile("pay-\\p{L}+") catch {
    _ => {
      eprintln("Invalid service pattern")
      @env.exit(1)
    }
  }
  for name in ["pay-api", "pay-支付", "repay-api", "pay-42"] {
    let full = service.full_match(name)
    let found = service.search(name)
    println("\{name}  full_match=\{full}  search=\{found}")
  }
}

///|
/// Document titles from a toy catalogue; pattern compilation is outside timing.
test "search in document titles" (b : @bench.T) {
  let regex = try! @iregexp.compile("[A-Za-z ]+:")
  let titles = [
    "Query Languages: A Practical Guide", "Data Validation Across Scripts", "Engineering Notes on Query Languages and Character Classification",
    "Release 2026: A Guide to MoonBit", "Unicode Text: Storage and Processing",
  ]
  b.bench(name="five document titles", fn() {
    let mut count = 0
    for title in titles {
      if regex.search(title) {
        count += 1
      }
    }
    b.keep(count)
  })
}

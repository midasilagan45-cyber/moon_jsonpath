# CLI document-number interoperability

RFC 9535 §2.3.5.2.2 compares interoperable numeric values mathematically; RFC 8259 §6 allows binary64 range and precision limits. A previous library release fixed long exponent cancellation in **query literals**. The CLI used the SDK's original JSON data parser, so the same valid decimal on the **document** side could still produce an incorrect finite Double. For example, the mathematical integer 1 spelled as a fractional prefix of 100,000 zeros and then 1e100001 returned no matching row for a query comparing to 1, despite the CLI succeeding with exit code 0.

The CLI now validates the original UTF-8/host input, JSON grammar and duplicate-key policy using the SDK first, with original number spelling retained. Its freshly parsed document values are repaired only for potentially clipped long decimal exponents. Query-literal and document conversion share the existing lexically-valid decimal normalization implementation in the module's internal package. External callers cannot import that package or acquire a new public API; a Json value supplied to the public library is still the caller's value, not text to reinterpret.

The current SDK caps explicit exponent magnitude at 100,000 before decimal displacement. A number with at least 32,768 UTF-16 units and exponent magnitude above that cap is a potential repair candidate. A validated JSON number contains at most three consecutive digit runs separated by at most four punctuation code units; a number that long necessarily contains a run longer than 4,096. Sampling this stride, then checking neighboring digits, avoids a full lexical pass over ordinary documents. When a long run is found, expand its maximal contiguous number-like span and require a potentially clipped explicit exponent at the end. A valid numeric token is delimited by JSON structure/whitespace, so its complete span is included. Rejected spans are skipped as a whole, preventing repeated scans of huge digit/punctuation chains. Plain long digit strings are excluded; quoted number-like strings with a clipped exponent can still cause a harmless extra tree visit, but only parsed Number entries with validated original reprs can be changed.

Repair visits the newly parsed document with explicit array and object cursors (stack proportional to nesting depth, not container width), replaces numeric leaves in their original containers, and retains the **original repr** for JSON serialization. It changes no member keys or order, and duplicate members are rejected before repair, not resolved last-wins. Error positions are obtained from the original source. Single-document and JSONL input share the same decoding boundary. The existing 16 MiB cap, native/linear-Wasm strict UTF-8, BOM policies, line-by-line behavior, and binary64 conversion strategy remain. This is not an arbitrary-precision number implementation or a fixed-memory guarantee.

For ordinary interoperable values, the repair corrects the decoded Double before evaluation; for non-interoperable values it uses the same existing binary64 conversion strategy as query-literal normalization, without claiming exact values beyond its supported range.

## Offline independent regression

The checked-in Python Decimal + binary64 oracle generates 144 fixed cases, then exercises the real CLI entrypoint on JS, Wasm, Wasm-GC and Native, including file/stdin routes where supported. It checks six comparisons, valid mathematical cancellation, ordinary/negative controls, original repr, large digit strings, duplicate/invalid JSON, CRLF/JSON Lines, and deeply nested input (up to 3,000 levels). The old 432 CLI process checks remain separately counted. Source fixtures are synthetic, no remote service, credentials or private customer data.

On stable 0.2.2 the frozen independent matrix passed 340/612 (272 real incorrect outcomes), including failure on exact integer 1 in inline, file/stdin, JSONL and nested document queries. The corrected pilot passed all 612/612. The acceptance runner includes this additional matrix, not in place of previous CLI coverage.

Reproduce with the repository's usual acceptance runner, or build the actual executables with the independent tool:

    python3 tools/query_document_numeric_holdout.py --library . --work /tmp/jsonpath-doc-numbers --expect-pass

Use a new output directory; retain the generated manifest and actual process output. These are local engineering checks, not an official competition score.

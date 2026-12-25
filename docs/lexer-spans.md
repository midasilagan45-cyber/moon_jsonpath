# Unicode lexer spans and diagnostics

The query lexer accepts UTF-8-decoded Unicode scalar text. See [RFC 9535
§2.1.1, §2.3.1.1](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.3.1.1).
MoonBit host strings use UTF-16 code units. A valid supplementary character
occupies two code units but one position in JSONPath error diagnostics.

The earlier lexer iterated a scalar at a time and rebuilt even untouched
quoted names and shorthand members using a StringBuilder. A CPU profile
of a long Unicode member query demonstrated this repeated work. The new
private cursor retains both the UTF-16 offset and the scalar count; it
combines a high code unit only when the following one is a low surrogate,
never reads past the text, and preserves positions independently from
host string length.

For shorthand identifiers, a run of permitted ASCII name/digit units and
non-ASCII scalars is validated and copied as one substring. For quoted
literals, the uninterrupted unescaped prefix is scanned at scalar boundaries.
The scanner stops before a delimiter, backslash, invalid surrogate or
control. An entirely unescaped value needs no builder. A known EOF, invalid
control, or raw isolated surrogate before the first escape needs no prefix
copy either. After a backslash the established scalar escape loop is
retained, and the valid raw prefix is appended once. More aggressive
per-escape span batching was rejected after measuring a substantial dense-
escape regression. The source cursor and buffer are local to a parse.
No cached AST, registry metadata, or user callbacks are introduced. Parser,
public APIs, query semantics, and error positions for prior valid Unicode
input are unchanged.

## RFC compatibility correction

A MoonBit host String can be intentionally constructed with an isolated
high or low UTF-16 surrogate code unit. Such a code unit cannot represent
a Unicode scalar and is excluded by the RFC's unescaped-string grammar.
Escaped unpaired surrogates were already rejected, but raw unpaired host
units inside a quoted query literal were accepted. This is now rejected
with LexError at the offending zero-based scalar offset. Both quote
forms and valid adjacent high/low pairs are specifically checked.

This deliberately changes behavior for non-RFC malformed host query
strings only. It does not prohibit valid surrogate pairs, escaped
supplementary characters, or any Unicode scalar name. The separate
NormalizedPath formatting API still preserves the previous behavior for
manually constructed non-scalar host data; such paths are outside the RFC
and are not promised to be accepted as queries. No UTF-8 CLI argument can
faithfully supply a raw isolated UTF-16 code unit; the test is an actual
public MoonBit String/API test, not a fabricated CLI event.

No imposed input cap, sandbox, or fixed-memory guarantee is introduced.
Very large valid queries still require storage for tokens/AST, parsed name
strings, and any escaped output. The optimization removes avoidable copies
in certain token paths, not the cost of arbitrary input. Existing CLI input
limits, malformed-query diagnostics, regex limits and evaluation rules stay
separate.

## Local reproduction

The independent scalar oracle generates raw and escaped name variants,
canonical paths and independently counted scalar positions:

    python3 tools/make_lexer_span_holdout.py

The process-level CLI check exercises long raw/escaped/dotted query names,
Unicode diagnostic positions, wide unions, deep functions, ordinary
and JSON Lines query reuse, and supported actual file inputs independently
from the original CLI test suites:

    python3 tools/query_lexer_span_smoke.py

The parser benchmark builds exact committed source snapshots. It isolates
each workload in its own process and uses a fixed seed for randomized pair
order. It validates the expected parse/result or diagnostic before timing,
keeps every raw sample and median, and covers short/large legal/illegal,
Unicode, escapes, wide unions and deep functions:

    taskset -c 3 python3 tools/benchmark_parser_spans.py --base 31c9d7b --out /tmp/parser-spans

## Measured scope and tradeoffs

The isolated parser candidate `f5b5022` and stable `31c9d7b` were measured
in randomized, paired JS/Native processes. Across 30 workloads on each
backend, 58 of 60 initial paired medians favored the candidate. The two
unfavorable JS controls (wide numeric union 0.895×, short invalid escape
0.983×) were retested with 13 pairs: 1.006× and 1.109× respectively. Both
initial losses are retained; neither establishes a universal speedup.
Dense escapes improved 1.33× JS / 1.31× Native, and a long astral literal
11.21× / 4.39× in the isolated parser workload. A 70,000-scalar stress
query parsed 180 times reduced measured Node peak RSS 185,876→52,028 KiB
and elapsed time 392.88→92.44 ms; Native time 95.05→21.61 ms, with no
meaningful peak RSS change. Actual Native CLI paired medians for long
ASCII, astral and invalid escape inputs were 1.25×, 1.11× and 1.14×;
JSON Lines was near unchanged. These are measured workloads, not contest
scores or general performance guarantees. The released combined version
was separately checked across all four backends and independent consumers.

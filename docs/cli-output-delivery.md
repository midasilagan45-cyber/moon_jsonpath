# Checked CLI output delivery

With `--jsonl --mode matches` the Git CLI sends each match separately and
waits for the write to complete on Node, Native and linear Wasm. It may
already have sent earlier matches from the same record when a write fails.
The reported line is the physical input line, even after records with no
matches or multiple matches. Wasm-GC uses the host's inline I/O behavior.
In Linux tests, writing to `/dev/full` or closing a pipe caused the
Wasm-GC host to abort (signal 6). A nonzero exit in those probes does
not establish a structured diagnostic. Always check the exit status.

The [process suite](../tools/query_output_write_smoke.py) closes the pipe
after reading the first complete match and part of the second from input
line 2. Several writes may already have reached the buffer. On checked targets
an invalid third record tests which failure wins. Wasm-GC uses a valid
third record, so a parse error cannot explain the nonzero status. The
suite checks that empty matches make no writes to `/dev/full`
and that Node drains 12,000 matches from one line before reporting an
error on the following input line.

CLI results are intended for Unix shell pipelines and downstream JSON/JSON Lines consumers, not just display. A failed stdout write must not be reported as success. An independent real process audit of the previous 0.2.3 source reproduced false exit 0 on Node and native with Linux's ENOSPC virtual output device (`/dev/full`) and a closed output pipe; linear Wasm trapped instead of returning a structured write error. When the inline JSON Lines consumer received a complete first row and part of a large second row before closing, previous Node/native code continued to parse a later invalid third record and reported the wrong first failure. File/stdin JSON Lines already used a checked asynchronous writer and correctly reported line 2.

The Node CLI now advances its private inline row cursor only from the public Writable write completion callback, with an error listener for the callback/error-event ordering and a microtask continuation to prevent synchronous recursion. No JavaScript async runtime dependency is needed. One line is in flight at a time: a slow reader is not an error and true write failures stop the operation. Native and linear Wasm reuse the existing async stdout text writer for all command results, including inline JSON Lines, ordinary values/nodes/paths/first/exists, check and help. This is independent of the destination filename; no special handling of `/dev/full` is used. The single-document and check output remains the same compact or pretty JSON plus newline. JSON Lines output failure uses exit 3, `output_write`, and the failed physical line; a single command output failure has no line. An invalid argument/document/query error before an attempted write is unchanged. Empty JSON Lines has no output and succeeds without a write.

Wasm-GC is deliberately not claimed to have checked output: its installed SDK host lacks supported async stdout, and errors use the host's existing stdout fallback. When stdout is unavailable, a nonzero host abort can occur, and even the diagnostic destination is unavailable. No claim is made that OS buffering commits data to disk durably, that a partially written failed row can be reconstructed, or that an arbitrary host provides the same behavior.

The regression runner executes actual release artifacts, not a mocked failure. It checks legitimate slow readers and exact UTF-8 results, closed pipe status, a partial JSONL second row before an invalid third row, and `/dev/full` on hosts where the real device exists. A further 12,000-record Node run verifies complete prior rows and the correct last error with no continuation stack growth or unexpected listener warnings. Regular failures retain structured JSON; payload contents and filesystem paths are not included in the output-write diagnostic. The tests are synthetic and offline:

```sh
python3 tools/query_output_write_smoke.py
python3 tools/verify_acceptance.py
```

The full verifier counts these output-delivery cases separately from the existing RFC/CLI/JSONL/document-number regression corpus. Portable non-POSIX hosts do not pretend to support the closed-POSIX-pipe/device-specific fault probes; normal success controls still execute. The independent deep output audit also verified 20,000 nested-array levels, deep object/mixed trees, 4096-level pretty output, original numeric spelling and all four backends; the installed SDK's parser/serializer are already stack-safe for those tested depths, and no new parser depth limit or replacement serializer is introduced. The 16 MiB input cap does not bound evaluation memory, output size or host resources.

#!/usr/bin/env python3
"""Actual CLI output-delivery regression, Linux/POSIX host aware.
No network or third-party Python dependencies. Only synthetic input. The
Wasm-GC SDK has no checked output writer; host failures need not be JSON.
"""
import argparse
import json
import os
from json_value_equal import json_value_equal
from pathlib import Path
import select
import stat
import subprocess
import sys
import tempfile
import time

from query_cli_smoke import Suite, TARGETS, ROOT, check, q

CHECKED = ("js", "wasm", "native")


class OutputSuite(Suite):
    def command(self, args):
        if self.target == "js":
            return [self.node, str(self.artifact), *args]
        if self.target == "native":
            return [str(self.artifact), *args]
        return [self.moonrun, str(self.artifact), "--", *args]

    def output_failure(self, name, code, stderr, line=None):
        check(code != 0, f"{self.target}/{name}: output failed but CLI exited 0")
        if self.target in CHECKED:
            error = json.loads(stderr)["error"]
            check(code == 3 and error["exit_code"] == 3 and error["kind"] == "output_write"
                  and json_value_equal(error.get("line"), line), f"{self.target}/{name}: wrong output diagnostic {error!r}")
        self.pass_(name, code)

    def full_device(self):
        # /dev/full is an existing virtual ENOSPC device, not an ordinary
        # file and not a special path recognized by the CLI under test.
        # A Wasm-GC write failure has no portable error payload. Keep
        # every input valid there so a parse failure cannot pass the test.
        tail = "{" if self.target in CHECKED else "[]"
        cases = [
            ("full_single", ["--query", "$", "--json", '{"x":1}', "--mode", "values"], None, b""),
            ("full_check", ["--query", "$", "--mode", "check"], None, b""),
            ("full_help", ["--help"], None, b""),
            ("full_matches_line2", ["--jsonl", "--mode", "matches", "--query", "$[*]", "--json",
                                    "[]\n[1,2]\n" + tail], 2, b""),
            ("full_inline_batch", ["--jsonl", "--query", "$", "--json", "[1]\n[2]\n"], 1, b""),
        ]
        if self.target in ("js", "native", "wasm"):
            cases.extend([
                ("full_stdin_single", ["--query", "$", "--stdin"], None, b"[1]"),
                ("full_stdin_batch", ["--jsonl", "--query", "$", "--stdin"], 1, b"[1]\n[2]\n"),
                ("full_stdin_matches_unterminated", ["--jsonl", "--query", "$[*]", "--mode", "matches", "--stdin"],
                 2, b"[]\n[1,2]"),
                ("full_stdin_matches", ["--jsonl", "--query", "$[*]", "--mode", "matches", "--stdin"],
                 2, b"[]\n[1,2]\n{"),
            ])
        for name, args, line, data in cases:
            with open("/dev/full", "wb", buffering=0) as out:
                proc = subprocess.run(self.command(args), cwd=self.repo, input=data, stdout=out,
                                      stderr=subprocess.PIPE, timeout=30)
            self.output_failure(name, proc.returncode, proc.stderr, line)
        # Empty batch really has no output. Returning success here proves
        # the CLI does not reject stdout before it has a line to emit.
        with open("/dev/full", "wb", buffering=0) as out:
            proc = subprocess.run(self.command(["--jsonl", "--query", "$", "--json", ""]), cwd=self.repo,
                                  stdout=out, stderr=subprocess.PIPE, timeout=30)
        check(proc.returncode == 0 and not proc.stderr, "empty batch should not attempt stdout write")
        self.pass_("full_empty_batch", 0)
        with open("/dev/full", "wb", buffering=0) as out:
            args = ["--jsonl", "--query", "$[*]", "--mode", "matches", "--json", "[]\nnull\n[]"]
            proc = subprocess.run(self.command(args), cwd=self.repo, stdout=out, stderr=subprocess.PIPE, timeout=30)
        check(proc.returncode == 0 and not proc.stderr, "misses should not attempt stdout write")
        self.pass_("full_matches_no_output", 0)
        if self.target in CHECKED:
            with open("/dev/full", "wb", buffering=0) as out:
                proc = subprocess.run(self.command(["--query", "$", "--json", "{"]), cwd=self.repo,
                                      stdout=out, stderr=subprocess.PIPE, timeout=30)
            check(proc.returncode == 4 and json.loads(proc.stderr)["error"]["kind"] == "invalid_json",
                  "input error before any stdout should retain its status")
            self.pass_("full_invalid_input_precedes_write", 4)

    def closed_pipe(self):
        # The reader is intentionally closed before stdout has a consumer.
        read_end, write_end = os.pipe()
        os.close(read_end)
        try:
            proc = subprocess.run(self.command(["--query", "$[0,0,0,0]", "--mode", "values", "--json", q(["x"*40000])]),
                                  cwd=self.repo, stdout=write_end, stderr=subprocess.PIPE, timeout=30)
        finally:
            os.close(write_end)
        self.output_failure("closed_single", proc.returncode, proc.stderr)

    def partial_batch(self, matches=False):
        # First complete result is demonstrably delivered, second is larger
        # than the pipe capacity. On checked targets a write failure on line
        # 2 must precede a parse failure on line 3. Use valid data on Wasm-GC.
        large = "工作🚦" * 6000
        if matches:
            # Read through the first match of record 2 and into its second.
            query, mode = "$[0,1,1,1,1]", "matches"
            expected = b'"first"\n"second"\n'
            second_row = ["second", large]
        else:
            query, mode = "$[0,0,0,0]", "values"
            expected = (q({"line": 1, "result": ["first"]*4})+"\n").encode()
            second_row = [large]
        tail = '{"dup":1,"\\u0064up":2}' if self.target in CHECKED else "[]"
        raw = '["first"]\n' + q(second_row) + "\n" + tail + "\n"
        cmd = self.command(["--query", query, "--mode", mode, "--jsonl", "--json", raw])
        proc = subprocess.Popen(cmd, cwd=self.repo, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        received = bytearray()
        try:
            deadline = time.monotonic()+30
            while len(received) < len(expected)+1024:
                remaining=deadline-time.monotonic()
                check(remaining>0 and select.select([proc.stdout],[],[],remaining)[0], "partial batch stalled")
                data=os.read(proc.stdout.fileno(),4096)
                check(bool(data), "second line not delivered even partially")
                received.extend(data)
            check(received.startswith(expected), "first row differs before partial close")
            check(len(received) < len(expected)+200000, "entire second row already delivered")
            proc.stdout.close()
            code=proc.wait(timeout=30)
            self.output_failure("partial_" + mode + "_line2", code, proc.stderr.read(), 2)
        finally:
            if proc.poll() is None:
                proc.kill();proc.wait()
            if proc.stdout:proc.stdout.close()
            proc.stderr.close()

    def slow_success(self):
        # Genuinely slow consumer, not a failed write. Each Unicode char is
        # split arbitrarily by pipe reads, but delivered UTF-8 bytes match.
        val = "工作🚦"*6000
        raw = q(["first"])+"\n"+q([val])+"\n"+q(["last"])
        expected = b"".join((q({"line":i+1,"result":[v]*4})+"\n").encode() for i,v in enumerate(("first",val,"last")))
        proc = subprocess.Popen(self.command(["--query", "$[0,0,0,0]", "--mode", "values", "--jsonl", "--json", raw]),
                                cwd=self.repo, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        received = bytearray()
        try:
            deadline=time.monotonic()+30
            while True:
                remaining=deadline-time.monotonic()
                check(remaining>0 and select.select([proc.stdout],[],[],remaining)[0], "slow consumer stalled")
                chunk=os.read(proc.stdout.fileno(),2048)
                if not chunk:break
                received.extend(chunk)
                check(len(received)<=len(expected), "unexpected output amplification")
                time.sleep(.001)
            code=proc.wait(timeout=30)
            check(code==0 and not proc.stderr.read() and received==expected, "slow consumer lost output")
            self.pass_("slow_consumer_complete", code)
        finally:
            if proc.poll() is None:proc.kill();proc.wait()
            proc.stdout.close();proc.stderr.close()

    def long_node_chain(self):
        # Thousands of completions must neither grow a synchronous stack
        # nor leave listeners or lose completed output at a later parse error.
        n = 12000
        raw = "\n".join(str(i % 10) for i in range(n)) + "\n{"
        expected = "".join(q({"line": i+1, "result": [i % 10]})+"\n" for i in range(n))
        code,out,err=self.invoke(["--jsonl", "--query", "$", "--mode", "values", "--json", raw])
        check(code==4 and out==expected, "long Node completed-prefix mismatch")
        error=json.loads(err)["error"]
        check(error["exit_code"]==4 and error["kind"]=="invalid_json" and error["line"]==n+1,
              "long Node wrong final error or unexpected listener warnings")
        self.pass_("long_node_checked_continuation", code)
        raw = q([i % 10 for i in range(n)]) + "\n{"
        expected = "".join(str(i % 10) + "\n" for i in range(n))
        code, out, err = self.invoke(["--jsonl", "--query", "$[*]", "--mode", "matches", "--json", raw])
        check(code == 4 and out == expected, "lost output inside a long match list")
        error = json.loads(err)["error"]
        check(error["kind"] == "invalid_json" and error["line"] == 2,
              "wrong input line after a long match list or unexpected listener warnings")
        self.pass_("long_node_matches_continuation", code)

    def run(self, posix, full):
        self.build()
        self.success("ordinary_result", ["--query", "$.id", "--json", '{"id":1}', "--mode", "values"], raw="[1]\n")
        self.success("ordinary_batch", ["--query", "$", "--jsonl", "--json", "null\nfalse", "--mode", "values"],
                     raw='{"line":1,"result":[null]}\n{"line":2,"result":[false]}\n')
        if self.target == "js":self.long_node_chain()
        if full:self.full_device()
        if posix:
            self.closed_pipe()
            self.partial_batch()
            self.partial_batch(matches=True)
            self.slow_success()


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--library", type=Path, default=ROOT)
    p.add_argument("--moon", default=os.environ.get("MOON_BIN", "moon"))
    p.add_argument("--moonrun", default=os.environ.get("MOONRUN_BIN", "moonrun"))
    p.add_argument("--node", default=os.environ.get("NODE_BIN", "node"))
    args=p.parse_args();repo=args.library.resolve();posix=os.name=="posix"
    try:full=posix and sys.platform.startswith("linux") and stat.S_ISCHR(os.stat("/dev/full").st_mode)
    except OSError:full=False
    targets={}
    with tempfile.TemporaryDirectory(prefix="jsonpath-output-write-") as tmp:
        for target in TARGETS:
            suite=OutputSuite(target,repo,args.moon,args.moonrun,args.node,Path(tmp));suite.run(posix,full);targets[target]=suite.passed
    print(json.dumps({"output_write_cli_passed":sum(targets.values()),"targets":targets,"posix_pipe":posix,"full_device":full,"status":"PASS"},ensure_ascii=False),flush=True)


if __name__=="__main__":main()

#!/usr/bin/env python3
"""Offline acceptance of the actual cmd/query executable on all four targets.

No third-party Python dependencies. Builds the real MoonBit entrypoint with
--frozen, passes real argv and real UTF-8 files/stdin, checks both output
channels, exit status, and parsed JSON. Synthetic fixtures only.
"""
from json_value_equal import json_value_equal, read_json
from pathlib import Path
import argparse
import hashlib
import json
import os
import subprocess
import tempfile

TARGETS = ("js", "wasm", "wasm-gc", "native")
LIMIT = 16 * 1024 * 1024
ROOT = Path(__file__).resolve().parent.parent
ANY = object()


def q(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


class Suite:
    def __init__(self, target, repo, moon, moonrun, node, work):
        self.target, self.repo, self.moon = target, repo, moon
        self.moonrun, self.node, self.work = moonrun, node, work
        self.passed = 0

    def build(self):
        cmd = [self.moon, "build", "--release", "--target", self.target,
               "--frozen", "--deny-warn", "-j", "1", "cmd/query"]
        result = subprocess.run(cmd, cwd=self.repo, capture_output=True, timeout=180)
        check(result.returncode == 0, f"{self.target} build failed: {result.stderr.decode('utf-8', errors='replace')}")
        root = self.repo / "_build" / self.target / "release" / "build" / "cmd" / "query"
        filename = {"js": "query.js", "wasm": "query.wasm", "wasm-gc": "query.wasm", "native": "query.exe"}[self.target]
        self.artifact = root / filename
        check(self.artifact.is_file(), f"missing build artifact: {self.artifact}")

    def invoke(self, args, data=None, *, via_moon=False, policy=None):
        if via_moon:
            cmd = [self.moon, "run", "--release", "--target", self.target, "--frozen",
                   "--deny-warn", "-j", "1", "cmd/query", "--", *args]
        elif self.target == "js":
            cmd = [self.node, str(self.artifact), *args]
        elif self.target in ("wasm", "wasm-gc"):
            p = ["--policy", str(policy)] if policy else []
            cmd = [self.moonrun, *p, str(self.artifact), "--", *args]
        else:
            cmd = [str(self.artifact), *args]
        proc = subprocess.run(cmd, cwd=self.repo, input=data if data is not None else b"",
                              capture_output=True, timeout=60)
        return proc.returncode, proc.stdout.decode("utf-8"), proc.stderr.decode("utf-8")

    def pass_(self, case, status):
        self.passed += 1
        print(q({"target": self.target, "case": case, "exit_code": status, "status": "PASS"}), flush=True)

    def success(self, case, args, expected=ANY, *, data=None, raw=None, via_moon=False, policy=None):
        rc, out, err = self.invoke(args, data, via_moon=via_moon, policy=policy)
        check(rc == 0 and err == "", f"{self.target}/{case}: rc={rc}, stdout={out[:400]!r}, stderr={err[:800]!r}")
        if raw is not None:
            check(out == raw, f"{self.target}/{case}: wrong raw JSON {out[:400]!r}")
        else:
            actual = read_json(out)
            if expected is not ANY:
                check(json_value_equal(actual, expected), f"{self.target}/{case}: {actual!r} != {expected!r}")
        self.pass_(case, rc)

    def failure(self, case, args, code, kind, *, data=None, pos=None,
                line=None, column=None, message_contains=None, absent=(), policy=None, host_diagnostic=None):
        rc, out, err = self.invoke(args, data, policy=policy)
        check(rc == code, f"{self.target}/{case}: rc={rc}, expected {code}; stdout={out[:300]!r}, stderr={err[:300]!r}")
        # The SDK documents eprintln falling back to stdout on Wasm-GC.
        payload = out if self.target == "wasm-gc" else err
        inactive = err if self.target == "wasm-gc" else out
        check(inactive == "", f"{self.target}/{case}: unexpected output on other channel {inactive[:300]!r}")
        if host_diagnostic is not None:
            # Moonrun itself emits one policy-denial line before the
            # guest's JSON error. Verify, rather than discard, that line.
            lines = payload.splitlines()
            check(len(lines) == 2 and lines[0].startswith(host_diagnostic),
                  f"{self.target}/{case}: unexpected host diagnostic {payload!r}")
            payload = lines[1]
        actual = read_json(payload)
        e = actual["error"]
        check(e["kind"] == kind and e["exit_code"] == code,
              f"{self.target}/{case}: incorrect structured diagnostic {e!r}")
        for k, v in (("position", pos), ("line", line), ("column", column)):
            if v is not None:
                check(json_value_equal(e.get(k), v), f"{self.target}/{case}: wrong {k} {e!r}, expected {v}")
        if message_contains is not None:
            check(message_contains in e["message"], f"{self.target}/{case}: wrong diagnostic {e!r}")
        for secret in absent:
            check(secret not in payload, f"{self.target}/{case}: leaked raw input into diagnostic")
        self.pass_(case, rc)

    def args(self, query, text, mode="nodes", *extra):
        return ["--query", query, "--json", text, "--mode", mode, *extra]

    def run(self):
        self.build()
        a = self.args
        # Public fixtures are synthetic, intentionally diverse and stable.
        logs = (self.repo / "examples" / "audit-log.json").read_text(encoding="utf-8")
        config = (self.repo / "examples" / "service-config.json").read_text(encoding="utf-8")
        query = '$[?(@.level=="WARN" || @.level=="ERROR") && @.latency_ms>=250].message'
        values = ["队列延迟 🚦", "disk write failed"]
        paths = ["$[1]['message']", "$[2]['message']"]
        self.success("nodes_default", ["--query",query,"--json",logs],
                     [{"path":p,"value":v} for p,v in zip(paths,values)])
        self.success("values", a(query,logs,"values"), values)
        self.success("paths", a(query,logs,"paths"), paths)
        self.success("first", a(query,logs,"first"), {"found": True,"value":values[0]})
        self.success("exists", a(query,logs,"exists"), True)
        self.success("config_root_reference", a('$.services[?@.enabled==true && @.timeout_ms>$.defaults.timeout_ms].name',config,"values"), ["worker"])
        self.success("config_missing", a('$.services[?!@.owner].name',config,"values"), ["legacy"])
        self.success("config_null", a('$.services[?@.owner==null].name',config,"values"), ["worker"])
        self.success("iregexp", a('$[?match(@.timestamp, "2026-12-24T09:00:0[12]Z")].message',logs,"values"), values)
        self.success("duplicates", a('$[0,0,-1]',"[null,2]","nodes"), [{"path":"$[0]","value":None},{"path":"$[0]","value":None},{"path":"$[1]","value":2}])
        self.success("reverse", a('$[::-2]',"[0,1,2,3,4]","values"), [4,2,0])
        self.success("wide_exact_step", a('$[::-9007199254740991]',"[1,2,3]","paths"), ["$[2]"])
        self.success("present_null_first", a('$.x','{"x":null}',"first"), {"found":True,"value":None})
        self.success("absent_first", a('$.x',"{}","first"), {"found":False})
        self.success("present_null_exists", a('$.x','{"x":null}',"exists"), True)
        self.success("absent_exists", a('$.x',"{}","exists"), False)
        self.success("empty_nodes", a('$[99]',"[1]","nodes"), [])
        self.success("null_root", a('$',"null","first"), {"found":True,"value":None})
        self.success("negative_inline", a('$',"-1","values"), [-1])
        self.success("unicode_key_path", a("$['a\\'b']['😀']",q({"a'b":{"😀":"茶\n"}}),"nodes"),
                     [{"path":"$['a\\'b']['😀']","value":"茶\n"}])
        self.success("escaped_key", a("$['line\\nbreak']",q({"line\nbreak":1}),"paths"),
                     ["$['line\\nbreak']"])
        self.success("pretty",a('$.x','{"x":{"n":1}}',"values","--pretty"),raw='[\n  {\n    "n": 1\n  }\n]\n')
        self.success("numeric_repr", a('$[*]',"[1.00e+0,-0,9007199254740993,1e400]","values"),
                     raw="[1.00e+0,-0,9007199254740993,1e400]\n")
        self.success("leading_bom_inline", a('$',"\ufeff[1]","values"), [[1]])
        self.success("large_inline", a('$.marker',q({"blob":"x"*100000,"marker":"large-ok"}),"values"), ["large-ok"])
        shifted = "0."+"0"*100000+"1e100001"
        self.success("numeric_cancellation", a('$[?@=='+shifted+']',"[1,0.1,10]","paths"), ["$[0]"])
        self.success("check_only", ["--query",query,"--mode","check"], {"valid":True})
        self.success("moon_run_actual_entrypoint", a('$.labels.区域',config,"values"), ["合肥"], via_moon=True)

        rc,out,err = self.invoke(["--help"])
        check(rc == 0 and not err and all(term in out for term in ("--stdin", "first", "check", "matches", "--jsonl")),
              f"{self.target}/help failed")
        self.pass_("help", rc)

        self.failure("syntax_error", a('$[1.0]',"[1]"),5,"query_parse",pos=2)
        self.failure("lexical_unicode_offset", ["--query","$['😀']#","--mode","check"],5,"query_lex",pos=6)
        self.failure("type_error", a('$[?length(@[*])==1]',"[[1]]"),5,"query_type",pos=10)
        self.failure("unknown_function", ["--query","$[?nosuch(@)]","--mode","check"],5,"unknown_function",pos=3)
        self.failure("empty_query",a("", "[]"),5,"query_parse",pos=0)
        self.failure("invalid_json_char",a('$','[\n"😀"😀]'),4,"invalid_json",line=2,column=4,message_contains="character")
        self.failure("json_eof",a('$','{"x":'),4,"invalid_json",message_contains="end")
        self.failure("duplicate_key",a('$','{"SYNTHETIC_PRIVATE_MARKER":1,"SYNTHETIC_PRIVATE_MARKER":2}'),4,"invalid_json",
                     message_contains="duplicate",absent=("SYNTHETIC_PRIVATE_MARKER",))
        self.failure("duplicate_escaped_key",a('$','{"a":1,"\\u0061":2}'),4,"invalid_json",message_contains="duplicate")
        depth=4000
        deep="["*depth+"7"+"]"*depth
        self.success("deep_document_query",a("$"+"[0]"*depth,deep,"first"),{"found":True,"value":7})
        self.success("deep_document_output",a("$",deep,"values"),raw="["+deep+"]\n")
        self.failure("two_bom",a('$',"\ufeff\ufeff[1]"),4,"invalid_json")
        self.failure("empty_json",a('$',""),4,"invalid_json")
        self.failure("no_args",[],2,"usage")
        self.failure("no_input",["--query","$"],2,"usage")
        self.failure("missing_query_value",["--query"],2,"usage")
        self.failure("missing_json_value",["--query","$","--json"],2,"usage")
        self.failure("duplicate_query",["--query","$","--query","$","--json","[]"],2,"usage")
        self.failure("duplicate_mode",a("$","[]","values","--mode","exists"),2,"usage")
        self.failure("duplicate_pretty",a("$","[]","values","--pretty","--pretty"),2,"usage")
        self.failure("conflicting_input",a("$","[]","values","--stdin"),2,"usage")
        self.failure("unknown_mode",a("$","[]","guess"),2,"usage")
        self.failure("unknown_arg",a("$","[]","values","SYNTHETIC_PRIVATE_MARKER"),2,"usage",absent=("SYNTHETIC_PRIVATE_MARKER",))
        self.failure("check_with_input",a("$","[]","check"),2,"usage")
        self.failure("help_with_args",["--help","--query","$"],2,"usage")

        # File and stdin cases are executed only on real SDK-supported hosts.
        # Wasm-GC must reject, rather than pretend to read them.
        large = self.work / "file with space 中文.json"
        big_text = q({"blob":"x"*1024*1024, "tail":"文件成功😀"}).encode("utf-8")
        large.write_bytes(big_text)
        digest = hashlib.sha256(large.read_bytes()).hexdigest()
        missing = self.work / "does-not-exist-SYNTHETIC_PRIVATE_MARKER.json"
        if self.target in ("js","native","wasm"):
            self.success("file_large_unicode_path",["--query","$.tail","--file",str(large),"--mode","values"],["文件成功😀"])
            check(hashlib.sha256(large.read_bytes()).hexdigest() == digest,"read-only file was changed")
            self.success("stdin_large",["--query","$.tail","--stdin","--mode","values"],["文件成功😀"],data=big_text)
            self.success("stdin_bom",["--query","$","--stdin","--mode","values"],[[1]],data=b"\xef\xbb\xbf[1]")
            self.failure("missing_file",["--query","$","--file",str(missing)],3,"input_read",absent=("SYNTHETIC_PRIVATE_MARKER",))
            malformed = self.work / "malformed.json"
            malformed.write_bytes(b'{"bad":"\xff"}')
            self.failure("malformed_utf8_file",["--query","$","--file",str(malformed)],3,"invalid_utf8")
            self.failure("malformed_utf8_stdin",["--query","$","--stdin"],3,"invalid_utf8",data=b'{"bad":"\xff"}')
            oversize = self.work / "oversize.json"
            with oversize.open("wb") as f: f.truncate(LIMIT+1)
            self.failure("input_limit_file",["--query","$","--file",str(oversize)],3,"input_limit")
            self.failure("input_limit_stdin",["--query","$","--stdin"],3,"input_limit",data=b" "*(LIMIT+1))
            # A valid file of exactly the limit should still parse, proving
            # the boundary is > limit, not >=, without huge JSON results.
            with oversize.open("wb") as f:
                f.write(b" "*(LIMIT-1));f.write(b"1")
            self.success("input_limit_exact",["--query","$","--file",str(oversize),"--mode","first"],{"found":True,"value":1})
            if self.target == "wasm":
                policy = self.work / "read-only-policy.json"
                policy.write_text(q({"fs":{"read":[str(self.work)]}}),encoding="utf-8")
                self.success("wasm_read_scoped_policy",["--query","$.tail","--file",str(large),"--mode","values"],["文件成功😀"],policy=policy)
                # The missing path is within the allowed directory; verify no
                # fallback to ambient files. Separate denied path is outside.
                outside = self.repo / "examples" / "audit-log.json"
                self.failure("wasm_policy_denied",["--query","$","--file",str(outside)],3,"input_read",policy=policy,host_diagnostic="Sandbox policy blocked file read:")
        else:
            self.failure("file_unsupported",["--query","$","--file",str(large)],3,"unsupported_input")
            self.failure("stdin_unsupported",["--query","$","--stdin"],3,"unsupported_input",data=b"null")
        print(q({"target":self.target,"passed":self.passed,"status":"SUMMARY"}),flush=True)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--library",type=Path,default=ROOT)
    p.add_argument("--targets",nargs="+",choices=TARGETS,default=list(TARGETS))
    p.add_argument("--moon",default=os.environ.get("MOON_BIN","moon"))
    p.add_argument("--moonrun",default=os.environ.get("MOONRUN_BIN","moonrun"))
    p.add_argument("--node",default=os.environ.get("NODE_BIN","node"))
    args=p.parse_args()
    repo=args.library.resolve()
    with tempfile.TemporaryDirectory(prefix="jsonpath-query-cli-") as temp:
        total=0
        for target in args.targets:
            work=Path(temp)/target
            work.mkdir()
            suite=Suite(target,repo,args.moon,args.moonrun,args.node,work)
            suite.run()
            total+=suite.passed
    print(q({"total_passed":total,"targets":args.targets,"status":"PASS"}))


if __name__=="__main__":main()

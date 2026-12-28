#!/usr/bin/env python3
"""Independent real-process JSON Lines oracle. No network or Python deps.

Reuses the old CLI suite's artifact builder/runner, not its JSON assertions.
Checks physical lines, exact values/path duplication, error/prefix behavior,
strict UTF-8, size boundary, and actual delivery before file/stdin EOF.
"""
from json_value_equal import json_value_equal, read_json
from pathlib import Path
import argparse, os, random, select, subprocess, tempfile, time
from query_cli_smoke import Suite, TARGETS, LIMIT, ROOT, q, check


def rows(*values):
    return [{"line": i+1, "result": v} for i,v in enumerate(values)]


def parse_lines(text):
    if not text:
        return []
    check(text.endswith("\n"), "truncated final output line")
    return [read_json(line) for line in text[:-1].split("\n")]


class BatchSuite(Suite):
    def args(self, query, mode, raw="", source="--json"):
        a = ["--jsonl","--query",query,"--mode",mode,source]
        if source != "--stdin":
            a.append(str(raw))
        return a

    def verify(self, name, args, expected, *, data=None, code=0, kind=None, line=None,
               position=None, via_moon=False, policy=None, host_line=None, absent=(), raw_check=None):
        rc,out,err = self.invoke(args,data=data,via_moon=via_moon,policy=policy)
        hint=f"{self.target}/{name}: rc={rc}, stdout={out[:180]!r}, stderr={err[:180]!r}"
        check(rc==code,hint)
        if host_line:
            channel = out if self.target=="wasm-gc" else err
            check(channel.startswith(host_line),hint)
            stripped=channel.split("\n",1)[1]
            if self.target=="wasm-gc":out=stripped
            else:err=stripped
        parsed=parse_lines(out)
        diagnostic=None
        if rc:
            if self.target=="wasm-gc":
                check(err=="",hint)
                check(bool(parsed),hint)
                diagnostic=parsed.pop()["error"]
            else:
                found=parse_lines(err)
                check(len(found)==1,hint)
                diagnostic=found[0]["error"]
            check(diagnostic["kind"]==kind and diagnostic["exit_code"]==code,hint)
            if line is not None:
                check(json_value_equal(diagnostic.get("line"),line),f"{hint}; wrong physical line {diagnostic!r}")
            if position is not None:
                check(json_value_equal(diagnostic.get("position"),position),hint)
            for secret in absent:check(secret not in q(diagnostic),hint)
        else:
            check(err=="",hint)
        check(json_value_equal(parsed,expected),f"{hint}; {len(parsed)} rows != {len(expected)} or row differs")
        if raw_check is not None:
            raw_check(out)
        self.pass_(name,rc)

    def live_stdin(self, matches=False):
        runner = ([self.node, str(self.artifact)] if self.target == "js" else
                  [str(self.artifact)] if self.target == "native" else
                  [self.moonrun, str(self.artifact), "--"])
        query, mode = ("$.message[*]", "matches") if matches else ("$.message", "first")
        cmd = runner + self.args(query, mode, source="--stdin")
        p=subprocess.Popen(cmd,cwd=self.repo,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
        pending=b""
        def receive(expected):
            nonlocal pending
            end=time.monotonic()+10
            while b"\n" not in pending:
                remaining=end-time.monotonic()
                check(remaining>0,f"{self.target}: batch output not available before EOF")
                check(select.select([p.stdout],[],[],remaining)[0],f"{self.target}: batch stalled with stdin open")
                chunk=os.read(p.stdout.fileno(),65536)
                check(bool(chunk),"process closed before a complete record")
                pending+=chunk
            got,pending=pending.split(b"\n",1)
            check(json_value_equal(read_json(got),expected),f"bad live result {got[:200]!r}")
        try:
            if matches:
                # An empty row must neither emit output nor delay later matches until EOF.
                p.stdin.write(b'{}\n{"message":[false,null,[3,4]]}\n')
                p.stdin.flush()
                for expected in (False, None, [3, 4]):
                    receive(expected)
                p.stdin.write(b'{"message":["last"]}')
                p.stdin.close()
                p.stdin = None
                out, err = p.communicate(timeout=10)
                check(p.returncode == 0 and not err and pending + out == b'"last"\n', "final matches row")
                self.pass_("live_matches_before_eof", 0)
                return
            # Do not close stdin or send the second row until the first arrives.
            p.stdin.write(q({"message":"first 🙂"}).encode()+b"\n");p.stdin.flush()
            receive({"line":1,"result":{"found":True,"value":"first 🙂"}})
            # Split supplementary UTF-8, then extend beyond an ordinary reader block.
            next_record=q({"message":"x"*10000+"工作🧭"}).encode()
            emoji="🧭".encode()
            cut=next_record.index(emoji)+2
            p.stdin.write(next_record[:cut]);p.stdin.flush()
            p.stdin.write(next_record[cut:]+b"\r\n");p.stdin.flush()
            receive({"line":2,"result":{"found":True,"value":"x"*10000+"工作🧭"}})
            p.stdin.write(b"{}");p.stdin.close();p.stdin=None
            out,err=p.communicate(timeout=10)
            check(p.returncode==0 and not err,"final stream exit")
            check(json_value_equal(parse_lines((pending+out).decode()), [{"line":3,"result":{"found":False}}]),"final non-LF record")
            self.pass_("live_stdin_before_eof",0)
        finally:
            if p.poll() is None:p.kill();p.wait()

    def match_lines(self):
        a = self.args
        values = [None, False, [1, 2], "汉字🙂\n", {"error": {"kind": "data"}}]
        self.verify("matches_kinds", a("$[*]", "matches", "[]\r\n" + q(values) + "\n[]"), values)
        self.verify("matches_duplicates", a("$[1,0,1]", "matches", "[1,2]\n[3,4]"), [2, 1, 2, 4, 3, 4])
        self.verify("matches_nothing", a("$.missing", "matches", "{}\n[]\nfalse"), [],
                    raw_check=lambda out: check(out == "", "a miss must emit no bytes"))
        self.verify("matches_many_misses", a("$[*]", "matches", "[]\n" * 12000 + '["end"]'), ["end"])
        self.verify("matches_numeric_text", a("$[*]", "matches", "[1.00e+0,-0,9007199254740993]\n[2e1]"),
                    [1, 0, 9007199254740993, 20],
                    raw_check=lambda out: check(out == "1.00e+0\n-0\n9007199254740993\n2e1\n", "numeric text"))
        self.verify("matches_query_before_document", a("$[?unknown(@)]", "matches", "{"), [],
                    code=5, kind="unknown_function")
        self.verify("matches_requires_jsonl", ["--query", "$", "--mode", "matches", "--json", "null"], [],
                    code=2, kind="usage")
        self.verify("matches_pretty", a("$", "matches", "null") + ["--pretty"], [], code=2, kind="usage")
        self.verify("matches_physical_line", a("$[*]", "matches", "[]\n[1,2,3]\n[]\n\n[4]"), [1, 2, 3],
                    code=4, kind="invalid_json", line=4)
        large = "工作🚦" * 5000
        self.verify("matches_drain_before_error", a("$[0,0,0,0]", "matches", "[]\n" + q([large]) + "\n{"),
                    [large] * 4, code=4, kind="invalid_json", line=3)
        if self.target != "wasm-gc":
            self.live_stdin(matches=True)
            self.verify("matches_invalid_utf8_stdin", a("$[*]", "matches", source="--stdin"), [1, 2],
                        data=b'[]\n[1,2]\n["\xff"]\n[3]', code=3, kind="invalid_utf8", line=3)

    def run(self):
        self.build()
        self.match_lines()
        a=self.args
        rng=random.Random(202612255485)
        items=[{"id":i,"message":rng.choice(["ok","故障🚦","literal\nline","U+2028:\u2028","BOM inside:\ufeff"])} for i in range(73)]
        source="\r\n".join(q(x) for x in items) # no final terminator
        self.verify("independent_73_row_oracle",a("$.id","values",source),rows(*[[i] for i in range(73)]))
        self.verify("independent_unicode_values",a("$.message","values",source),rows(*[[x["message"]] for x in items]))
        raw='{"x":[1,null]}\n{"x":[]}\r\n{}\nnull\n'
        self.verify("duplicate_nodes",a("$.x[0,0,-1]","nodes",raw),rows(
            [{"path":"$['x'][0]","value":1},{"path":"$['x'][0]","value":1},{"path":"$['x'][1]","value":None}],[],[],[]))
        self.verify("duplicate_paths",a("$.x[0,0,-1]","paths",raw),rows(["$['x'][0]","$['x'][0]","$['x'][1]"],[],[],[]))
        self.verify("plain_root_each_record",a("$","values",'null\nfalse\n1\n"text"\n[]\n{}'),rows([None],[False],[1],["text"],[[]],[{}]))
        self.verify("first_null_missing",a("$.x","first",'{"x":null}\n{}\n{"x":false}'),rows({"found":True,"value":None},{"found":False},{"found":True,"value":False}))
        self.verify("exists_null_missing",a("$.x","exists",'{"x":null}\n{}\n{"x":false}'),rows(True,False,True))
        self.verify("cached_regexp_independent_docs",a("$[?search(@.msg,'error')].msg","values",'[{"msg":"error disk"},{"msg":"ok"}]\n[{"msg":"error io"},{"msg":"no"}]\n[]'),
                    rows(["error disk"],["error io"],[]))
        self.verify("lossless_numeric_representations",a("$","values","[1.00e+0,-0,9007199254740993]\n2e1"),
                    rows([[1,0,9007199254740993]],[20]),
                    raw_check=lambda out: check("[1.00e+0,-0,9007199254740993]" in out and "[2e1]" in out,"number spelling lost"))
        self.verify("empty_stream",a("$","exists",""),[])
        self.verify("final_lf_no_false_blank",a("$","exists","null\n"),rows(True))
        self.verify("final_crlf_no_false_blank",a("$","exists","null\r\n"),rows(True))
        self.verify("blank_initial",a("$","values","\ntrue"),[],code=4,kind="invalid_json",line=1)
        self.verify("blank_middle",a("$","values","null\n \t\r\ntrue"),rows([None]),code=4,kind="invalid_json",line=2)
        self.verify("blank_terminal",a("$","values","null\n\n"),rows([None]),code=4,kind="invalid_json",line=2)
        self.verify("bom_first",a("$","exists","\ufeffnull\ntrue"),[],code=4,kind="invalid_json",line=1)
        self.verify("bom_later",a("$","exists","null\n\ufefftrue"),rows(True),code=4,kind="invalid_json",line=2)
        self.verify("duplicate_hidden_key",a("$","exists",'null\n{"SYNTHETIC_PRIVATE_MARKER":1,"SYNTHETIC_PRIVATE_MARKER":2}\ntrue'),
                    rows(True),code=4,kind="invalid_json",line=2,absent=("SYNTHETIC_PRIVATE_MARKER",))
        self.verify("invalid_last_no_lf",a("$","exists",'null\n{"secret-marker":'),rows(True),code=4,kind="invalid_json",line=2,absent=("secret-marker",))
        self.verify("not_multiline_json",a("$","exists",'[\n 1,\n 2\n]'),[],code=4,kind="invalid_json",line=1)
        self.verify("compile_error_before_record",a("$['😀']#","first","{"),[],code=5,kind="query_lex",position=6)
        self.verify("query_invalid_even_empty",a("$[?unknown(@)]","first",""),[],code=5,kind="unknown_function")
        self.verify("repeat_flag",a("$","values","null")+["--jsonl"],[],code=2,kind="usage")
        self.verify("pretty_conflict",a("$","values","null")+["--pretty"],[],code=2,kind="usage")
        self.verify("check_conflict",["--jsonl","--query","$","--mode","check"],[],code=2,kind="usage")
        # A later error must not truncate a prior >pipe-capacity output row.
        large="x"*49000
        self.verify("drain_full_successful_prefix",a("$[0,0,0,0,0,0,0,0]","values",q([large])+"\n{"),rows([large]*8),code=4,kind="invalid_json",line=2)
        self.verify("public_moon_run",a("$.id","values",q(items[0])+"\n"+q(items[1])),rows([0],[1]),via_moon=True)
        if self.target in ("js","wasm","native"):
            path=self.work/"audit log 📑.jsonl"
            payload=source.encode()
            path.write_bytes(payload)
            self.verify("real_unicode_file_path",a("$.id","values",path,source="--file"),rows(*[[i] for i in range(73)]))
            check(path.read_bytes()==payload,"file changed")
            self.verify("invalid_utf8_stdin",a("$","exists",source="--stdin"),rows(True),data=b'true\n"\xff"\nfalse',code=3,kind="invalid_utf8",line=2)
            path.write_bytes(b'true\r\n"\xf0\x9f"\nfalse')
            self.verify("invalid_utf8_file",a("$","exists",path,source="--file"),rows(True),code=3,kind="invalid_utf8",line=2)
            self.verify("missing_file",a("$","exists",self.work/"SYNTHETIC_PRIVATE_MARKER",source="--file"),[],code=3,kind="input_read",line=1,absent=("SYNTHETIC_PRIVATE_MARKER",))
            exact=b"null\n"+b" "*(LIMIT-5-2)+b"1\n";check(len(exact)==LIMIT,"bad size fixture")
            self.verify("stdin_exact_total_cap",a("$","values",source="--stdin"),rows([None],[1]),data=exact)
            self.verify("stdin_total_cap_plus_one",a("$","values",source="--stdin"),rows([None],[1]),data=exact+b"0",code=3,kind="input_limit",line=3)
            path.write_bytes(exact[:-1])
            self.verify("file_limit_without_final_lf",a("$","values",path,source="--file"),rows([None],[1]))
            # A syntactically valid token ending exactly at the cap is not
            # a complete final record if extra bytes subsequently arrive.
            path.write_bytes(b"null\n"+b" "*(LIMIT-5-1)+b"1"+b"0")
            self.verify("file_oversize_unterminated_row",a("$","values",path,source="--file"),rows([None]),code=3,kind="input_limit",line=2)
            path.write_bytes(b" "* (LIMIT-1)+b"1")
            self.verify("file_exact_max_single_record",a("$","first",path,source="--file"),rows({"found":True,"value":1}))
            path.write_bytes(b" " * LIMIT+b"1")
            self.verify("file_over_max_single_record",a("$","first",path,source="--file"),[],code=3,kind="input_limit",line=1)
            path.write_bytes(b"")
            self.verify("empty_file",a("$","exists",path,source="--file"),[])
            self.live_stdin()
            if self.target=="wasm":
                policy=self.work/"ro.json";policy.write_text(q({"fs":{"read":[str(self.work)]}}))
                self.verify("policy_scoped_file",a("$","exists",path,source="--file"),[],policy=policy)
                self.verify("policy_blocked_file",a("$","exists",self.repo/"examples/audit-log.json",source="--file"),[],code=3,kind="input_read",line=1,policy=policy,host_line="Sandbox policy blocked file read:")
        else:
            self.verify("unsupported_stdin",a("$","exists",source="--stdin"),[],code=3,kind="unsupported_input",data=b"null")
            self.verify("unsupported_file",a("$","exists",self.work/"x.jsonl",source="--file"),[],code=3,kind="unsupported_input")


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--library",type=Path,default=ROOT)
    p.add_argument("--moon",default=os.environ.get("MOON_BIN","moon"))
    p.add_argument("--moonrun",default=os.environ.get("MOONRUN_BIN","moonrun"))
    p.add_argument("--node",default=os.environ.get("NODE_BIN","node"))
    p.add_argument("--targets",nargs="+",choices=TARGETS,default=list(TARGETS))
    args=p.parse_args()
    counts={}
    with tempfile.TemporaryDirectory(prefix="jsonpath-jsonl-") as temp:
        for target in args.targets:
            work=Path(temp)/target;work.mkdir()
            s=BatchSuite(target,args.library.resolve(),args.moon,args.moonrun,args.node,work)
            s.run();counts[target]=s.passed
    print(q({"jsonl_passed":sum(counts.values()),"targets":counts,"status":"PASS"}))


if __name__=="__main__":
    main()

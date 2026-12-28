"""Generate a local MoonBit black-box test for each upstream RFC 9535 CTS case.
Usage: python3 tools/make_cts_tests.py /path/to/cts.json
The input data is upstream's BSD-2-licensed corpus, not our own test cases.
"""
import hashlib
import json
import pathlib
import sys

CTS_SHA256 = "9041d15d892e65c6ded600581abed3c2fa988c3987e4dff91db90e5a2eede858"
root = pathlib.Path(__file__).resolve().parent.parent
raw = pathlib.Path(sys.argv[1]).read_bytes()
if hashlib.sha256(raw).hexdigest() != CTS_SHA256:
    sys.exit("Unrecognized CTS snapshot; use the revision in docs/validation.md")
cases = json.loads(raw)["tests"]
# Keep one test per CTS case. Check direct, prepared and general value APIs
# against each other in addition to the upstream value/location expectation.
blocks = ["""///|
fn cts_invalid_selector(selector : String) -> Unit raise Error {
  let expected : @jsonpath.JsonPathError? = try {
    ignore(@jsonpath.parse(selector))
    None
  } catch { e => Some(e) }
  assert_true(expected is Some(_))
  let direct : @jsonpath.JsonPathError? = try {
    ignore(@jsonpath.query_values(selector, Json::null()))
    None
  } catch { e => Some(e) }
  assert_eq(direct, expected, msg=selector)
  let prepared : @jsonpath.JsonPathError? = try {
    ignore(@jsonpath.prepare_values(selector))
    None
  } catch { e => Some(e) }
  assert_eq(prepared, expected, msg=selector)
}"""]
def encode(val):
    # ASCII JSON on a MoonBit raw line; do not reinterpret quotes or Unicode.
    return json.dumps(val,ensure_ascii=True,separators=(",",":"))
for i, case in enumerate(cases):
    lines = [f'///|\ntest "CTS {i:03}" {{',
             '  let raw_selector =', '    #|' + encode(case["selector"]),
             '  guard @json.parse(raw_selector) is Json::String(selector) else { fail("invalid fixture") }']
    if case.get("invalid_selector"):
        lines.append('  cts_invalid_selector(selector)')
    else:
        alternatives = (list(zip(case["results"], case["results_paths"], strict=True))
                        if "results" in case else [(case["result"], case["result_paths"])])
        lines.extend(['  let raw_doc =', '    #|' + encode(case["document"]),
                      '  let raw_options =', '    #|' + encode(alternatives),
                      '  let doc = @json.parse(raw_doc)',
                      '  let nodes = @jsonpath.query(selector, doc)',
                      '  assert_eq(@jsonpath.query_values(selector, doc), nodes.map(n => n.value), msg=selector)',
                      '  assert_eq(@jsonpath.prepare_values(selector).eval_values(doc), nodes.map(n => n.value), msg=selector)',
                      '  let pair = Json::array([Json::array(nodes.map(n => n.value)), Json::array(nodes.map(n => Json::string(n.path.to_string())))])',
                      '  guard @json.parse(raw_options) is Json::Array(opts) else { fail("invalid options") }',
                      '  assert_true(opts.any(opt => pair.equal(opt)))'])
    lines.append('}')
    blocks.append('\n'.join(lines))
(root/"upstream_cts_test.mbt").write_text('// Generated from jsonpath-standard/jsonpath-compliance-test-suite (BSD-2).\n// Copyright 2020 VMware, Inc. See third_party/jsonpath-cts/{LICENSE,NOTICE}.\n'+'\n\n'.join(blocks)+'\n',encoding='utf-8')
print("Generated",len(cases),"standard tests")

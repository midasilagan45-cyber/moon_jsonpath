"""Project only the public fields the benchmark reads. Never run the input."""
from collections import Counter
import json
import re
from urllib.request import urlopen

from bench_support import verified

INPUTS = {
    "lockfile": (
        "microsoft/TypeScript/c63de15a992d37f0d6cec03ac7631872838602cb/package-lock.json",
        "472c30604eef217bec1b807a81590f07cd5cad765e57757948606c6b727a3642",
        "ca238b965912972d3221c9317885ef280e3cdd65c041e454df6f06568ff049b7",
    ),
    "openapi": (
        "kubernetes/kubernetes/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json",
        "d3b0cdc2fda15c753206d25ab459dc7c12df64e2fd652b6809687471ea751c37",
        "a4212cc6962e40c5aaf1d99600e304ecf869c3e5cebaaeb1b78cf6c9fe59a08a",
    ),
}


def lockfile(source):
    packages = {k: {key: v[key] for key in ("version", "resolved", "integrity") if key in v}
                for k, v in source["packages"].items()}
    rows = packages.values()
    counts = Counter(row["version"] for row in rows if "version" in row)
    common = counts.most_common(1)[0][0]
    rare = next(r["version"] for r in rows if counts[r.get("version")] == 1
                and "integrity" in r and "resolved" in r)

    def selection(label, version):
        query = f'$.packages[?@.version == {json.dumps(version)} && @.integrity].resolved'
        want = [r["resolved"] for r in rows if r.get("version") == version
                and "integrity" in r and "resolved" in r]
        return label, query, want

    cases = [
        selection("common", common), selection("rare", rare),
        selection("missing", "0.0.0-not-a-version"),
        ("all", "$.packages.*.resolved", [r["resolved"] for r in rows if "resolved" in r]),
        ("reverse", f'$.packages[?@.integrity && @.version == {json.dumps(common)}].resolved',
         selection("common", common)[2]),
    ]
    return {"packages": packages}, cases


def openapi(source):
    def operation(item):
        obj = {k: item[k] for k in ("operationId",) if k in item}
        if "200" in item.get("responses", {}):
            obj["responses"] = {"200": None}
        return obj

    def field(item):
        if not isinstance(item, dict):
            return {}
        if isinstance(item.get("items"), dict) and "$ref" in item["items"]:
            return {"type": item.get("type"), "items": {"$ref": item["items"]["$ref"]}}
        return {"type": item["type"]} if "type" in item else {}

    paths = {k: {m: operation(o) for m, o in v.items() if isinstance(o, dict)}
             for k, v in source["paths"].items()}
    defs = {}
    key = "x-kubernetes-group-version-kind"
    for name, schema in source["definitions"].items():
        d = {k: schema[k] for k in ("required", key) if k in schema}
        d["properties"] = {k: field(v) for k, v in schema.get("properties", {}).items()}
        defs[name] = d
    ops = [o for v in paths.values() for o in v.values() if "operationId" in o]
    fields = [p for d in defs.values() for p in d["properties"].values()]
    queries = [
        ("all_ops", "$.paths.*.*.operationId", [o["operationId"] for o in ops]),
        ("list_ops", '$.paths.*[?@.operationId && match(@.operationId,"list.*")].operationId',
         [o["operationId"] for o in ops if re.fullmatch("list.*", o["operationId"])]),
        ("required3", "$.definitions[?@.required && count(@.required[*])>=3].required",
         [d["required"] for d in defs.values() if len(d.get("required", [])) >= 3]),
        ("kinds", f"$.definitions[?@['{key}']]['{key}']", [d[key] for d in defs.values() if key in d]),
        ("response200", "$.paths.*[?@.operationId && @.responses['200']].operationId",
         [o["operationId"] for o in ops if "200" in o.get("responses", {})]),
        ("arrayrefs", "$.definitions.*.properties[?@.type == 'array' && @.items['$ref']].items['$ref']",
         [p["items"]["$ref"] for p in fields if p.get("type") == "array" and "$ref" in p.get("items", {})]),
        ("pod_type", "$['definitions']['io.k8s.api.core.v1.PodSpec']['properties']['containers'].type",
         [defs["io.k8s.api.core.v1.PodSpec"]["properties"]["containers"]["type"]]),
        ("all_types", "$.definitions.*.properties.*.type", [p["type"] for p in fields if "type" in p]),
    ]
    return {"paths": paths, "definitions": defs}, queries


def fixture(name, local=None):
    url, source_hash, fixture_hash = INPUTS[name]
    if local:
        raw = (local / url.split("/")[-1]).read_bytes()
    else:
        with urlopen("https://raw.githubusercontent.com/" + url, timeout=60) as f:
            raw = f.read(5_000_000)
    source = json.loads(verified(raw, source_hash, url))
    doc, cases = (lockfile if name == "lockfile" else openapi)(source)
    lines = json.dumps(dict(doc=doc, cases=cases), ensure_ascii=False, indent=1).splitlines()
    # Keep generated functions below compiler limits. A split replaces whitespace.
    chunks = [lines[i:i + 4000] for i in range(0, len(lines), 4000)]
    text = ""
    for i, chunk in enumerate(chunks):
        text += f"///|\nfn fixture_chunk_{i}() -> String {{\n let raw =\n"
        text += "".join("  #|" + line + "\n" for line in chunk) + " raw\n}\n\n"
    text += "///|\nfn load_inputs() -> Json {\n let raw=StringBuilder()\n"
    text += "".join(f" raw.write_string(fixture_chunk_{i}())\n" for i in range(len(chunks)))
    text += " try! @json.parse(raw.to_string())\n}\n"
    return verified(text.encode(), fixture_hash, name), {n: len(v) for n, _, v in cases}

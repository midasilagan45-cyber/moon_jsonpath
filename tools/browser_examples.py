"""Bundle only the three public examples. Keep expected results out of the page."""
from check_examples import ROOT, cases, q


def samples():
    examples = {}
    for key, path, query, mode, _ in cases(ROOT):
        if key == "catalog":  # Prefer the nodes view of the same input.
            continue
        examples[key] = {
            "file": path.name,
            "format": path.suffix[1:],
            "query": query,
            "mode": mode,
            "document": path.read_bytes().decode("utf-8"),
        }
    if list(examples) != ["locations", "payments", "endpoints"]:
        raise ValueError("Unexpected example set")
    return examples


if __name__ == "__main__":
    (ROOT / "web" / "samples.mjs").write_text(
        "export const samples = " + q(samples()) + ";\n", encoding="utf-8")

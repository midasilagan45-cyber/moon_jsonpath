"""Bundle the public examples and replayed timings, never their expected outputs."""
from check_examples import ROOT, cases, q
from report_scenarios import TARGETS, prepared_study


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


def comparisons():
    # The report verifies the archive digest, fixture and logs, then grades
    # unrounded medians. Only display numbers are rounded for the UI.
    primary, _, first, _ = prepared_study()
    results = {}
    for row in primary[1] + first[1]:
        group = results.setdefault(row["case"], {})
        group[row["target"]] = {
            "ratios": [[f"{r:.3f}", w] for r, w in row["ratios"]],
            "aa": [f"{r:.3f}" for r, _ in row["aa"]] if row["flag"] else None,
            "verdict": row["verdict"],
        }
    expected = {f"{mode}-{sample}" for mode in ("direct", "prepared", "first")
                for sample in ("catalog", "payments", "endpoints")}
    if set(results) != expected or any(list(rows) != list(TARGETS) for rows in results.values()):
        raise ValueError("Incomplete browser comparison")
    return results


if __name__ == "__main__":
    (ROOT / "web" / "samples.mjs").write_text(
        "export const samples = " + q(samples()) + ";\n"
        "export const comparisons = " + q(comparisons()) + ";\n", encoding="utf-8")

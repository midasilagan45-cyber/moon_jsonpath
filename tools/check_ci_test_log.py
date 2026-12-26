"""Require a single, complete MoonBit regular-suite summary in each CI job."""
import argparse
from pathlib import Path
import sys

from verify_acceptance import REGULAR_MIN, TARGETS, test_counts_ok, test_summaries


def validated_summary(output: str) -> tuple[int, int, int] | None:
    summaries = test_summaries(output)
    if len(summaries) != 1:
        return None
    total, passed, failed = map(int, summaries[0])
    if not test_counts_ok(total, passed, failed, full=False):
        return None
    return total, passed, failed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, choices=TARGETS)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    try:
        summary = validated_summary(args.log.read_text(encoding="utf-8"))
    except (OSError, UnicodeError) as error:
        print(f"CI {args.target}: cannot read test summary: {error}", file=sys.stderr)
        return 1
    if summary is None:
        print(
            f"CI {args.target}: expected exactly one summary with at least "
            f"{REGULAR_MIN} tests, all passed and zero failures",
            file=sys.stderr,
        )
        return 1
    total, passed, failed = summary
    print(f"CI {args.target}: {passed}/{total} passed, {failed} failed "
          f"(minimum {REGULAR_MIN})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

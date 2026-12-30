"""Run generated projects against the published package, using synthetic inputs only."""
from pathlib import Path
import os
import subprocess
import tempfile
import zipfile

from bench_support import OWN, verified

ROOT = Path(__file__).resolve().parents[1]
FILES = {"README.md", "moon.mod", "moon.pkg", "main.mbt", "query_wbtest.mbt", "query.sh"}


def run(path, *cmd, fail=False):
    p = subprocess.run(cmd, cwd=path, capture_output=True, timeout=90)
    if (p.returncode != 0) != fail:
        raise RuntimeError(f"{path.name}: {cmd} exited {p.returncode}\n{p.stdout!r}\n{p.stderr!r}")
    return p.stdout, p.stderr


def check(folder, release):
    generated = folder / "projects"
    run(ROOT, "node", "tools/test_browser_recipes.mjs", str(generated))
    cases = sorted(generated.glob("*.zip"))
    if not cases:
        raise ValueError("No projects generated")
    for project in cases:
        dest = folder / project.stem
        with zipfile.ZipFile(project) as archive:
            if sorted(archive.namelist()) != sorted(FILES) or archive.testzip() is not None:
                raise ValueError(f"Invalid ZIP: {project.name}")
            archive.extractall(dest)
        release.extractall(dest / ".mooncakes" / OWN)
        expected = project.with_suffix(".txt").read_bytes()
        test = ["moon", "test", "--target", "js", "--frozen", "--deny-warn"]
        out, err = run(dest, *test)
        if b"Total tests: 1, passed: 1, failed: 0" not in out + err or b"blackbox-only" in err:
            raise ValueError(f"Test not run: {project.name}")
        actual, _ = run(dest, "moon", "run", "--target", "js", "--frozen", ".")
        cli, _ = run(dest, "bash", "query.sh")
        # The single-document CLI omits value on a first-mode miss.
        cli_expected = b'{"found":false}\n' if expected == b'{"found":false,"value":null}\n' else expected
        if actual != expected or cli != cli_expected:
            raise ValueError(f"Output differs from the Worker: {project.name}")
        if project.stem == "0-json-values":
            source = dest / "query_wbtest.mbt"
            before, sep, after = source.read_text(encoding="utf-8").partition("let expected")
            if not sep:
                raise ValueError("Missing expected value")
            source.write_text(before + 'let expected : String = "wrong"\n  assert_eq' +
                              after.split("  assert_eq", 1)[1], encoding="utf-8")
            out, err = run(dest, *test, fail=True)
            if b"failed: 1" not in out + err:
                raise ValueError("A changed expectation must fail its assertion")
            print("Negative control: deliberately wrong result rejected")
    print(f"{len(cases)} generated projects: program, Bash CLI and regression test PASS")


if __name__ == "__main__":
    home = Path(os.environ.get("MOON_HOME", Path.home() / ".moon"))
    cached = home / "registry/cache" / OWN / "0.4.0.zip"
    verified(cached.read_bytes(), "be3bead56c024c93f063c135a2ae5fd5aeac9124ae82da6eacc6231f0a704776", OWN)
    with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(cached) as package:
        check(Path(tmp), package)

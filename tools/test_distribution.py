"""Reject weakened ZIP contents and drift between CLI commands and guide output."""
from contextlib import redirect_stdout
from hashlib import sha256
from io import StringIO
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from check_distribution import (
    CHECKSUM, CONTENT_SHA256, ROOT, REQUIRED, VERSION,
    content_digest, guide, install_distribution, inventory, validate,
)


class DistributionTests(unittest.TestCase):
    def test_expected_release_scope(self):
        production = {"eval.mbt", "internal/decimal/normalize.mbt", "cmd/query/cli.mbt",
                      "iregexp/nfa.mbt", "examples/iregexp/moon.pkg", "examples/read-only-policy.json"}
        outside = {"tools/check_distribution.py", "cmd/filter_bench/moon.pkg",
                   "docs/selector-scenarios.zip", "web/index.html", "handoff.md"}
        self.assertEqual(inventory(REQUIRED | production | outside), REQUIRED | production)
        for path in ["internal/decimal/normalize.mbt", "NOTICE", "cmd/query/jsonl.mbt",
                     "third_party/unicode/LICENSE.txt", "MOONCAKES.md"]:
            with self.subTest(path=path), self.assertRaisesRegex(ValueError, "absent"):
                inventory(REQUIRED - {path})

    def test_package_bytes_and_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "moon.mod").write_text("expected", encoding="utf-8")
            path = root / "example.zip"
            for files, error in [
                ({"moon.mod": "expected"}, None),
                ({"moon.mod": "wrong"}, "Different package bytes"),
                ({"moon.mod": "expected", "../file": "invalid"}, "Unexpected package inventory"),
                ({"file": "wrong"}, "Unexpected package inventory"),
                ({"moon.mod": "ExpecteD"}, "Different package bytes"),
            ]:
                with zipfile.ZipFile(path, "w") as z:
                    for name, value in files.items():
                        z.writestr(name, value)
                if not error:
                    validate(path, root, {"moon.mod"})
                else:
                    with self.assertRaisesRegex(ValueError, error):
                        validate(path, root, {"moon.mod"})

    def test_unsafe_member(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / "unsafe.zip"
            with zipfile.ZipFile(path, "w") as z:
                z.writestr("../outside", "invalid")
            with self.assertRaisesRegex(ValueError, "Unsafe package path"):
                validate(path, root, {"../outside"})

    def test_zip_digest_before_extraction(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "example.zip"
            with zipfile.ZipFile(archive, "w") as z:
                z.writestr("moon.mod", "expected")
            with patch("check_distribution.CHECKSUM", sha256(archive.read_bytes()).hexdigest()):
                with redirect_stdout(StringIO()):
                    library, actual = install_distribution(root / "good", archive)
                self.assertEqual(actual, sha256(archive.read_bytes()).hexdigest())
                self.assertEqual((library / "moon.mod").read_bytes(), b"expected")
                altered = archive.read_bytes().replace(b"expected", b"ExpecteD")
                archive.write_bytes(altered)
                with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
                    install_distribution(root / "bad", archive)
                self.assertFalse((root / "bad").exists())

    def test_zip_rejects_symlink(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "moon.mod").write_bytes(b"target")
            archive = root / "example.zip"
            entry = zipfile.ZipInfo("moon.mod")
            entry.create_system = 3
            entry.external_attr = 0o120777 << 16
            with zipfile.ZipFile(archive, "w") as z:
                z.writestr(entry, b"target")
            with self.assertRaisesRegex(ValueError, "Unsafe package path"):
                validate(archive, root, {"moon.mod"})

    def test_guide_is_complete(self):
        text = (ROOT / "MOONCAKES.md").read_text(encoding="utf-8")
        args, _, _, pkg, main, _ = guide(text, VERSION)
        self.assertIn("nodes", args)
        self.assertIn('@jp', pkg)
        self.assertIn('prepare_values', main)
        for before, after in (("@" + VERSION, "@0.0.0"), ("--mode nodes", "--mode paths"),
                              ("--json ", "--file "), ('["pay-db"]', '["pay-api"]'),
                              ("--target js", "--target typo"), ("```moonbit", "```text")):
            with self.subTest(before=before), self.assertRaises(ValueError):
                guide(text.replace(before, after), VERSION)

    def test_recorded_fingerprints(self):
        guide_text = (ROOT / "docs/distribution.md").read_text(encoding="utf-8")
        for value in [CHECKSUM, CONTENT_SHA256]:
            self.assertEqual(guide_text.count(value), 1)
        self.assertNotEqual(CHECKSUM, CONTENT_SHA256)

    def test_source_options_cannot_be_combined(self):
        for tool, commands in [
            ("check_iregexp_consumer.py", [["--registry", "--repacked", "test.zip"],
                                           ["--registry", "--distribution", "test.zip"],
                                           ["--repacked", "one.zip", "--distribution", "two.zip"]]),
            ("compare_releases.py", [["--replay", "--repacked", "one.zip"],
                                     ["--replay", "--distribution", "two.zip"],
                                     ["--out", "never", "--repacked", "one.zip", "--distribution", "two.zip"]]),
        ]:
            for args in commands:
                with self.subTest(tool=tool, args=args), tempfile.TemporaryDirectory() as tmp:
                    p = subprocess.run([sys.executable, "-B", str(ROOT / "tools" / tool), *args],
                                       cwd=tmp, capture_output=True, timeout=15)
                    self.assertEqual(p.returncode, 2, p.stderr)
                    self.assertIn(b"usage:", p.stderr)
                    self.assertFalse(list(Path(tmp).iterdir()))

    def test_repacked_identity_is_separate_from_exact_zip(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            first, second = root / "a.zip", root / "b.zip"
            with zipfile.ZipFile(first, "w") as z:
                z.writestr("LICENSE", "x")
                z.writestr("iregexp/a.mbt", "y")
            with zipfile.ZipFile(second, "w", compression=zipfile.ZIP_DEFLATED) as z:
                z.writestr("iregexp/a.mbt", "y")
                z.writestr("LICENSE", "x")
            # No shared serializer between this expectation and the implementation.
            expected = sha256(b"LICENSE\0" + sha256(b"x").digest()
                              + b"iregexp/a.mbt\0" + sha256(b"y").digest()).hexdigest()
            self.assertEqual(content_digest(first.read_bytes()), expected)
            self.assertEqual(content_digest(second.read_bytes()), expected)
            with patch("check_distribution.CHECKSUM", sha256(first.read_bytes()).hexdigest()), \
                    patch("check_distribution.CONTENT_SHA256", expected):
                with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
                    install_distribution(root / "strict", second)
                self.assertFalse((root / "strict").exists())
                with redirect_stdout(StringIO()):
                    lib, actual = install_distribution(root / "local", second, repacked=True)
                self.assertEqual(actual, sha256(second.read_bytes()).hexdigest())
                self.assertEqual((lib / "iregexp/a.mbt").read_bytes(), b"y")

    def test_repacked_wrong_paths_and_bytes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "bad.zip"
            expected = sha256(b"LICENSE\0" + sha256(b"x").digest()).hexdigest()
            with patch("check_distribution.CONTENT_SHA256", expected):
                for files in [{"license": "x"}, {"LICENSE": "X"}, {}, {"LICENSE": "x", "extra": ""}]:
                    with zipfile.ZipFile(archive, "w") as z:
                        for name, value in files.items():
                            z.writestr(name, value)
                    with self.subTest(files=files), self.assertRaisesRegex(ValueError, "Content SHA-256"):
                        install_distribution(root / "no", archive, repacked=True)
                    self.assertFalse((root / "no").exists())

    def test_repacked_non_regular_members(self):
        with tempfile.TemporaryDirectory() as tmp:
            archive = Path(tmp) / "bad.zip"
            for name in ("a/../b", "a//b", "/root", "a\\b", "./file", "D:/file", "symlink"):
                with zipfile.ZipFile(archive, "w") as z:
                    entry = zipfile.ZipInfo(name)
                    if name == "symlink":
                        entry.create_system = 3
                        entry.external_attr = 0o120777 << 16
                    z.writestr(entry, b"x")
                with self.subTest(name=name), self.assertRaisesRegex(ValueError, "Unexpected ZIP"):
                    content_digest(archive.read_bytes())

    def test_repacked_duplicate_and_limits(self):
        with tempfile.TemporaryDirectory() as tmp:
            archive = Path(tmp) / "bad.zip"
            with zipfile.ZipFile(archive, "w") as z:
                z.writestr("LICENSE", b"x")
                with self.assertWarns(UserWarning):
                    z.writestr("LICENSE", b"x")
            with self.assertRaisesRegex(ValueError, "Duplicate"):
                content_digest(archive.read_bytes())
            with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as z:
                z.writestr("file", b"0" * 2_000_001)
            with self.assertRaisesRegex(ValueError, "excessive"):
                content_digest(archive.read_bytes())
            with zipfile.ZipFile(archive, "w") as z:
                for index in range(513):
                    z.writestr(str(index), b"")
            with self.assertRaisesRegex(ValueError, "excessive"):
                content_digest(archive.read_bytes())
            with self.assertRaisesRegex(ValueError, "too large"):
                content_digest(b"0" * 2_000_001)

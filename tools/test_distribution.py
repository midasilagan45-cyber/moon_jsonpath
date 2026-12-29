"""Reject weakened ZIP contents and drift between CLI commands and guide output."""
from hashlib import sha256
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from check_distribution import ROOT, REQUIRED, VERSION, guide, install_distribution, inventory, validate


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
                library = install_distribution(root / "good", archive)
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

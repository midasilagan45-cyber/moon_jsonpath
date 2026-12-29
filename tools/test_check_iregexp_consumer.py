"""Negative controls for the independent package and release checks."""
from hashlib import sha256
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from check_iregexp_consumer import LOCK, OWN, ROOT, check_build, example, verify_install


class StandaloneTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.build = self.root / "_build/js/release/build"

    def test_guide(self):
        mod, pkg, program, output = example()
        self.assertNotIn(OWN, mod)
        self.assertIn(f'"{OWN}/iregexp"', pkg)
        self.assertIn('@re.compile(', program)
        self.assertIn("repay-api  整串=false  子串=true", output)

    def test_use_packaged_guide(self):
        directory = self.root / "iregexp"
        directory.mkdir()
        guide = (ROOT / "iregexp/README.md").read_text(encoding="utf-8")
        (directory / "README.md").write_text(guide.replace("--target js", "--target typo"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "命令"):
            example(self.root)

    def test_wrong_guide_commands(self):
        guide = (ROOT / "iregexp/README.md").read_text(encoding="utf-8")
        for before, after in [("moon add " + OWN + "@", "moon add " + OWN + "@9."),
                              ("moon run --target js", "moon run --target nope")]:
            with self.subTest(before=before), patch.object(Path, "read_text", return_value=guide.replace(before, after)):
                with self.assertRaisesRegex(ValueError, "命令"):
                    example()

    def test_workspace_and_registry(self):
        for prefix in ("", ".mooncakes"):
            with self.subTest(prefix=prefix):
                project = self.root / ("workspace" if not prefix else "registry")
                target = project / "_build/js/release/build" / prefix / OWN / "iregexp"
                target.mkdir(parents=True)
                (target / "iregexp.core").write_bytes(b"example")
                check_build(project, "js", registry=bool(prefix))
                with self.assertRaisesRegex(ValueError, "构建产物不符"):
                    check_build(project, "js", registry=not prefix)
                (target.parent / "jsonpath.core").write_bytes(b"unexpected")
                with self.assertRaisesRegex(ValueError, "构建产物不符"):
                    check_build(project, "js", registry=bool(prefix))

    def test_mixed_sources(self):
        for prefix in ("", ".mooncakes"):
            target = self.build / prefix / OWN / "iregexp"
            target.mkdir(parents=True)
            (target / "iregexp.core").write_bytes(b"duplicate")
        for registry in (True, False):
            with self.assertRaisesRegex(ValueError, "构建产物不符"):
                check_build(self.root, "js", registry=registry)

    def test_missing_package_or_wrong_module(self):
        with self.assertRaisesRegex(ValueError, "构建产物不符"):
            check_build(self.root, "js", registry=False)
        unrelated = self.build / "other/jsonpath/iregexp"
        unrelated.mkdir(parents=True)
        (unrelated / "iregexp.core").write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError, "构建产物不符"):
            check_build(self.root, "js", registry=False)

    def test_modified_installation_or_archive(self):
        archive = self.root / "registry/cache" / OWN / "0.0.1.zip"
        archive.parent.mkdir(parents=True)
        with zipfile.ZipFile(archive, "w") as package:
            package.writestr("hello", b"hello")
        digest = sha256(archive.read_bytes()).hexdigest()
        app = self.root / "consumer"
        module = app / ".mooncakes" / OWN
        module.mkdir(parents=True)
        with patch.dict(LOCK, {OWN: ("0.0.1", digest)}), patch.dict(os.environ, {"MOON_HOME": str(self.root)}):
            with self.assertRaisesRegex(ValueError, "清单"):
                verify_install(app)
            (module / "hello").write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "内容"):
                verify_install(app)
            archive.write_bytes(b"invalid")
            with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
                verify_install(app)

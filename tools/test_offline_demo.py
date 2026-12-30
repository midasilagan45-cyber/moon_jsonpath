"""Ensure that disconnected demos carry both engines and every license."""
import base64
from contextlib import redirect_stdout
from hashlib import sha256
from io import StringIO
from pathlib import Path
import re
import tempfile
import unittest
import zipfile

from offline_demo import ARCHIVE, NOTICES, classic_engine, offline_page, package, stage_pages


class OfflineDemoTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        web = Path(__file__).resolve().parents[1] / "web"
        for name in ("index.html", "iregexp.html", "style.css", "iregexp.css", "app.mjs",
                     "evaluate.mjs", "recipes.mjs", "worker.mjs", "iregexp-worker.mjs", "iregexp.mjs"):
            (self.root / name).write_bytes((web / name).read_bytes())
        # Small test modules only. Staging tests the real compiled engines in Node.
        for prefix, name in (("", "run_jsonpath_text"), ("iregexp-", "run_iregexp")):
            (self.root / (prefix + "engine.mjs")).write_text(
                f"function fn() {{}}\nexport {{ fn as {name} }}\n", encoding="utf-8")
        (self.root / "samples.mjs").write_text(
            "export const samples = {}, comparisons = {};\n", encoding="utf-8")
        for name in NOTICES:
            file = self.root / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(name.encode())
        self.zip = self.root / ARCHIVE

    def test_zip_is_repeatable_and_contains_only_expected_files(self):
        other = self.root / "next.zip"
        (self.root / "private.txt").write_bytes(b"should not ship")
        with redirect_stdout(StringIO()):
            package(self.root, self.zip)
            package(self.root, other)
        self.assertEqual(self.zip.read_bytes(), other.read_bytes())
        with zipfile.ZipFile(self.zip) as z:
            self.assertEqual(z.namelist(), sorted((*NOTICES, "index.html", "iregexp.html", "README.txt")))
            for name in NOTICES:
                self.assertEqual(z.read(name), (self.root / name).read_bytes())
            self.assertIn("index.html", z.read("README.txt").decode("utf-8-sig"))
            self.assertIn(b"run_jsonpath_text", z.read("index.html"))
            self.assertNotIn(b"run_jsonpath_text", z.read("iregexp.html"))
            self.assertIn(b"run_iregexp", z.read("iregexp.html"))
            self.assertNotIn(b"run_iregexp", z.read("index.html"))
        with self.assertRaises(FileExistsError):
            package(self.root, self.zip)

    def test_csp_and_navigation(self):
        for regex in (False, True):
            page = offline_page(self.root, regex)
            for tag, directive in (("script", "script"), ("style", "style")):
                blocks = re.findall(fr"<{tag}[^>]*>(.*?)</{tag}>", page, re.S)
                self.assertEqual(len(blocks), 1)
                h = base64.b64encode(sha256(blocks[0].encode()).digest()).decode()
                self.assertIn(f"{directive}-src 'sha256-{h}';", page)
            self.assertIn("worker-src blob:; connect-src 'none'", page)
            self.assertNotIn("unsafe-inline", page)
            self.assertNotIn("unsafe-eval", page)
            self.assertNotIn('href="./', page)
            self.assertNotIn(ARCHIVE, page)
            self.assertIn('href="index.html#example=payments"' if regex else 'href="iregexp.html"', page)

    def test_online_pages_request_only_their_own_worker(self):
        dest = self.root / "site"
        dest.mkdir()
        stage_pages(self.root, dest)
        self.assertEqual({file.name for file in dest.iterdir()}, {
            "index.html", "worker.mjs", "iregexp.html", "iregexp-worker.mjs"})
        for name, worker, entry in (("index.html", "worker.mjs", "run_jsonpath_text"),
                                    ("iregexp.html", "iregexp-worker.mjs", "run_iregexp")):
            page = (dest / name).read_text(encoding="utf-8")
            module = (dest / worker).read_text(encoding="utf-8")
            self.assertIn(f'new Worker("./{worker}", {{ type: "module" }})', page)
            self.assertIn("worker-src 'self'; connect-src 'none'", page)
            self.assertIn(f'href="{ARCHIVE}" download', page)
            self.assertIn(entry, module)
            self.assertNotIn(entry, page)
            self.assertNotRegex(page, r'unsafe-inline|unsafe-eval|<link\b|<script[^>]+\bsrc=')
            self.assertNotRegex(page + "\n" + module, r'(?m)^\s*import\b')
            for tag in ("script", "style"):
                [body] = re.findall(fr"<{tag}[^>]*>(.*?)</{tag}>", page, re.S)
                h = base64.b64encode(sha256(body.encode()).digest()).decode()
                self.assertIn(f"{tag}-src 'sha256-{h}';", page)
        with self.assertRaises(FileExistsError):
            stage_pages(self.root, dest)

    def test_missing_license_fails_before_packaging(self):
        for name in NOTICES:
            with self.subTest(name=name):
                path = self.root / name
                path.write_bytes(b"")
                with self.assertRaisesRegex(ValueError, "Empty license"):
                    package(self.root, self.zip)
                self.assertFalse(self.zip.exists())
                path.write_bytes(name.encode())

    def test_ambiguous_exports_and_import_drift(self):
        for module in ("", "export { x as other }", "export { x as run, y as run }",
                       "export { x as run }\nexport { y as other }"):
            with self.subTest(module=module), self.assertRaises(ValueError):
                classic_engine(module, "run")
        (self.root / "samples.mjs").write_text('import "./extra.mjs";\n', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Unexpected import"):
            offline_page(self.root, False)

    def test_reject_unsafe_inline_resources(self):
        for name, suffix in [("app.mjs", "</SCRIPT>"), ("iregexp.mjs", "<!--"), ("style.css", "</style >")]:
            path = self.root / name
            source = path.read_bytes()
            path.write_bytes(source + suffix.encode())
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "Unsafe inline"):
                offline_page(self.root, name == "iregexp.mjs")
            path.write_bytes(source)

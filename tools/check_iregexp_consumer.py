#!/usr/bin/env python3
"""用独立 MoonBit 项目编译并核对 iregexp/README.md 中的完整示例。"""
import argparse
import io
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

from bench_support import OWN, ROOT, verified
from check_distribution import VERSION, CHECKSUM, DISTRIBUTION, install_distribution
from verify_acceptance import TARGETS, test_summaries


LOCK = {OWN: (VERSION, CHECKSUM)}


def example(library=ROOT):
    guide = (library / "iregexp/README.md").read_text(encoding="utf-8")
    # Validate commands as data. Never execute prose from the guide.
    for command in (f"moon add {DISTRIBUTION}", "moon run --target js --frozen ."):
        if guide.count(f"`{command}`") != 1:
            raise ValueError(f"指南命令与示例不符 · {command}")
    blocks = re.findall(r"^```(moonbit|text)\n(.*?)^```$", guide, re.M | re.S)
    if [tag for tag, _ in blocks] != ["moonbit"] * 3 + ["text"]:
        raise ValueError("需要按顺序给出 moon.mod、moon.pkg、main.mbt 和预期输出")
    mod, pkg, program, stdout = (value for _, value in blocks)
    if re.findall(r'"([^"]+)"', pkg) != [f"{OWN}/iregexp", "executable"]:
        raise ValueError("示例只能导入 /iregexp 子包")
    return mod, pkg, program, stdout


def verify_install(project):
    version, digest = LOCK[OWN]
    home = Path(os.environ.get("MOON_HOME", Path.home() / ".moon"))
    archive = home / "registry/cache" / OWN / f"{version}.zip"
    data = verified(archive.read_bytes(), digest, DISTRIBUTION)
    root = project / ".mooncakes" / OWN
    files = {p.relative_to(root).as_posix(): p for p in root.rglob("*") if p.is_file()}
    with zipfile.ZipFile(io.BytesIO(data)) as package:
        names = [entry.filename for entry in package.infolist() if not entry.is_dir()]
        if not files or sorted(files) != sorted(names):
            raise ValueError("安装目录与固定归档文件清单不符")
        for name, path in files.items():
            if path.read_bytes() != package.read(name):
                raise ValueError(f"安装内容与固定归档不符 · {name}")
    print(f"{DISTRIBUTION} · {len(files)} 个文件 · SHA-256 {digest}")


def check_build(project, target, *, registry):
    # The build directory is always fresh. Registry paths insert .mooncakes/
    # before the module, while a workspace member starts at the module name.
    root = project / "_build" / target / "release/build"
    base = f".mooncakes/{OWN}" if registry else OWN
    expected = f"{base}/iregexp/iregexp.core"
    names = (p.relative_to(root).as_posix() for p in root.rglob("*.core") if p.is_file())
    module = [name for name in names if name.startswith((OWN + "/", f".mooncakes/{OWN}/"))]
    if module != [expected]:
        raise ValueError(f"{target} 构建产物不符，预期本模块只生成 {expected}，实际为 {module}")


def exercise(project, targets, registry, *, library=ROOT):
    def run(*args):
        proc = subprocess.run(["moon", *args], cwd=project, capture_output=True,
                              encoding="utf-8", timeout=240)
        if proc.returncode:
            raise RuntimeError(f"moon {' '.join(args)}\n{proc.stdout}{proc.stderr}")
        return proc.stdout, proc.stderr

    mod, pkg, program, stdout = example(library)
    if not registry:
        mod += '\nimport {\n  "' + DISTRIBUTION + '",\n}\n'
    (project / "moon.mod").write_text(mod, encoding="utf-8")
    if registry:
        run("add", DISTRIBUTION)
        verify_install(project)
    else:
        run("work", "init", ".", str(library))
        print("本地源码" if library == ROOT else DISTRIBUTION + " ZIP", "· 独立工作区 · 仅导入 /iregexp")
    (project / "moon.pkg").write_text(pkg, encoding="utf-8")
    (project / "main.mbt").write_text(program, encoding="utf-8")
    cases = ROOT / "tools/iregexp_consumer_test.mbt.txt"
    (project / "main_test.mbt").write_bytes(cases.read_bytes())
    for target in targets:
        args = ["--target", target, "--deny-warn", "--frozen", "-j", "1", "."]
        run("check", *args)
        run("build", "--release", *args)
        check_build(project, target, registry=registry)
        out, _ = run("run", "--release", *args)
        if out != stdout:
            raise ValueError(f"{target} 运行输出与指南不符 · {out!r}")
        if target == "js":
            quick, _ = run("run", "--target", "js", "--frozen", ".")
            if quick != stdout:
                raise ValueError("指南中的 JS 快速运行命令输出不符")
        out, err = run("test", *args)
        if test_summaries(out + "\n" + err) != [("4", "4", "0")]:
            raise ValueError(f"{target} 需完整通过四项外部测试\n{out}{err}")
        print(f"{target} · 仅生成子包 iregexp.core · 示例输出一致 · 外部测试 4/4")
    print(stdout, end="")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--registry", action="store_true", help="使用 Mooncakes 发行包，可能联网")
    source.add_argument("--distribution", type=Path, help="使用固定 SHA-256 的本地发行包 ZIP")
    source.add_argument("--repacked", type=Path, help="按固定文件路径和内容校验本地重打包 ZIP")
    parser.add_argument("--target", choices=(*TARGETS, "all"), default="all")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="only-iregexp-") as tmp:
        archive = args.distribution or args.repacked
        library = ROOT
        if archive:
            library, _ = install_distribution(Path(tmp), archive, repacked=bool(args.repacked))
        app = Path(tmp) / "consumer"
        app.mkdir()
        exercise(app, TARGETS if args.target == "all" else [args.target], args.registry, library=library)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.SubprocessError, RuntimeError, ValueError, zipfile.BadZipFile) as exc:
        sys.exit(f"独立子包验证失败 · {exc}")

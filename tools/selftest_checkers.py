"""给每个检查器注入一个已知错误，确认它真的会失败。

为什么需要这个：曾经符号检查器因为 Windows 路径分隔符静默跳过了 `hud.*`，
"全部通过"其实是空的。检查器自己坏了的时候，它不会告诉你——它会一直绿。

四个用例：
  1. 场景里 parent 指向不存在的节点   -> validate_godot_project.py 必须失败
  2. 脚本里 $节点 写错                -> validate_godot_project.py 必须失败
  3. GameData.XXX 拼错                -> check_gamedata_refs.py 必须失败
  4. hud.方法 拼错                    -> check_symbols.py 必须失败

用法（在仓库根目录）：python tools/selftest_checkers.py
"""
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = HERE.parent / "game"
TMP = HERE / "_selftest_tmp"

CASES = [
    {
        "name": "场景 parent 指向不存在的节点",
        "file": "scenes/main.tscn",
        "old": '[node name="Arena" type="Node2D" parent="."]',
        "new": '[node name="Arena" type="Node2D" parent="NoSuchParent"]',
        "checker": "validate_godot_project.py",
        "expect": "parent",
    },
    {
        "name": "脚本里的 $节点路径写错",
        "file": "scripts/hud.gd",
        "old": "$HPLabel.text",
        "new": "$HPLabelMissing.text",
        "checker": "validate_godot_project.py",
        "expect": "HPLabelMissing",
    },
    {
        "name": "GameData 字段拼错",
        "file": "scripts/game.gd",
        "old": "GameData.RUN_TIME",
        "new": "GameData.RUN_TIMES",
        "checker": "check_gamedata_refs.py",
        "expect": "RUN_TIMES",
    },
    {
        "name": "hud 方法名拼错",
        "file": "scripts/game.gd",
        "old": "hud.hide_upgrades()",
        "new": "hud.hide_upgrade()",
        "checker": "check_symbols.py",
        "expect": "hide_upgrade",
    },
]


def run_checker(checker: str, root: Path) -> tuple[int, str]:
    report = HERE / "_selftest_report.txt"
    cmd = [sys.executable, str(HERE / checker), str(root)]
    if checker == "validate_godot_project.py":
        cmd.append(str(report))
    res = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = (res.stdout or "") + (res.stderr or "")
    if checker == "validate_godot_project.py" and report.exists():
        out = report.read_text(encoding="utf-8", errors="replace")
    return res.returncode, out


results = []
for case in CASES:
    if TMP.exists():
        shutil.rmtree(TMP)
    shutil.copytree(SRC, TMP, ignore=shutil.ignore_patterns(".godot", "build"))
    target = TMP / case["file"]
    text = target.read_text(encoding="utf-8")
    if case["old"] not in text:
        results.append((case["name"], False, "找不到要替换的内容，用例失效"))
        continue
    target.write_text(text.replace(case["old"], case["new"], 1), encoding="utf-8")
    code, out = run_checker(case["checker"], TMP)
    ok = code != 0 and case["expect"] in out
    results.append((case["name"], ok, f"exit={code}"))

for p in (TMP,):
    if p.exists():
        shutil.rmtree(p)
for f in ("_selftest_report.txt", "_check_report.txt"):
    p = HERE / f
    if p.exists():
        p.unlink()

print("校验器自测：注入已知错误，检查器必须报错\n")
for name, ok, detail in results:
    print(f"  {'✓' if ok else '✗'} {name}  ({detail})")

failed = [r for r in results if not r[1]]
print()
if failed:
    print(f"✗ {len(failed)} 个用例没被抓到——对应的检查器不可信")
    sys.exit(1)
print(f"✓ {len(results)} 个用例全部被抓到，检查器可信")
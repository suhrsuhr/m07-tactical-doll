"""提交前静态检查：不启动引擎，几秒跑完。

用法（在仓库根目录）：
    python tools/run_checks.py                # 默认查 tools/../game
    python tools/run_checks.py path/to/game   # 查别的副本

全部 ✓ 才提交。任何一项 ✗ 都说明"引擎跑到那行会炸"，别急着 push。
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else HERE.parent / "game"

# (显示名, 脚本, 是否把检查报告写到第二个参数)
CHECKS = [
    ("场景层级 / $节点路径 / 输入动作", "validate_godot_project.py", True),
    ("跨脚本方法签名（hud.xxx / player.xxx）", "check_symbols.py", False),
    ("GameData 字段引用", "check_gamedata_refs.py", False),
]


def run(script: str, want_report: bool) -> tuple[int, str]:
    report = HERE / "_check_report.txt"
    cmd = [sys.executable, str(HERE / script), str(PROJECT)]
    if want_report:
        cmd.append(str(report))
    res = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = (res.stdout or "") + (res.stderr or "")
    if want_report and report.exists():
        out = report.read_text(encoding="utf-8", errors="replace")
        report.unlink()
    return res.returncode, out


def main() -> int:
    if not (PROJECT / "project.godot").exists():
        print(f"✗ 找不到工程：{PROJECT / 'project.godot'}")
        return 2
    print(f"检查 {PROJECT}\n")
    failed = 0
    for label, script, want_report in CHECKS:
        code, out = run(script, want_report)
        ok = code == 0
        failed += 0 if ok else 1
        print(f"  {'✓' if ok else '✗'} {label}")
        if not ok:
            for line in out.strip().splitlines()[:20]:
                print(f"      {line}")
    print()
    if failed:
        print(f"✗ {failed} 项没通过")
        return 1
    print(f"✓ {len(CHECKS)} 项全部通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
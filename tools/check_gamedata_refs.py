"""检查 GameData.<成员> 的引用是否都在 data.gd 里真实存在。

这类拼写错误在 Godot 里要等到运行时才会炸，属于最容易漏的一类。
"""
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
data_file = ROOT / "scripts" / "data.gd"
src = data_file.read_text(encoding="utf-8")

members = set()
members.update(re.findall(r"^const\s+(\w+)", src, flags=re.MULTILINE))
members.update(re.findall(r"^static\s+func\s+(\w+)", src, flags=re.MULTILINE))

problems = []
used = {}
for gd in sorted(ROOT.rglob("*.gd")):
    if gd == data_file:
        continue
    text = gd.read_text(encoding="utf-8")
    for name in re.findall(r"GameData\.(\w+)", text):
        used.setdefault(name, set()).add(gd.name)
        if name not in members:
            problems.append(f"{gd.name}: GameData.{name} 不存在")

print("data.gd 成员:", sorted(members))
print("被引用的成员:", sorted(used))
if problems:
    print("\n问题:")
    for p in problems:
        print("  -", p)
    sys.exit(1)
print("\nOK: 所有 GameData 引用都有定义")
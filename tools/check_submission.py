"""提交前自查：按"评审克隆仓库后打开"的视角检查 submission/。

检查项：
  1. 根目录必须有 README.md / PROCESS.md / game/；game/project.godot 存在
  2. 不能把 .godot 缓存目录带进仓库
  3. 单个文件不超过 5 MB（GitHub 网页预览会很难受）
  4. Markdown 里的相对链接必须真实存在（断链是最容易露怯的细节）
  5. 不能出现本机绝对路径、API Key / token / 密码
"""
import re
import sys
from pathlib import Path

ROOT = (Path(sys.argv[1]).resolve() if len(sys.argv) > 1
        else Path(__file__).resolve().parent.parent)
print("仓库根 =", ROOT)
problems: list[str] = []
notes: list[str] = []

# 1. 结构
for need in ["README.md", "PROCESS.md", "game", "game/project.godot"]:
    if not (ROOT / need).exists():
        problems.append(f"缺少 {need}")

# 2. 缓存目录（被 .gitignore 排除的算"本地残留"，提醒打包时别带上）
gitignored = set()
gi = ROOT / "game" / ".gitignore"
if gi.exists():
    gitignored = {l.strip() for l in gi.read_text(encoding="utf-8").splitlines() if l.strip() and not l.startswith("#")}
cache_kb = 0.0
for junk in ROOT.rglob(".godot"):
    files = [f for f in junk.rglob("*") if f.is_file()]
    cache_kb = sum(f.stat().st_size for f in files) / 1024
    covered = any(g in (".godot", ".godot/") for g in gitignored)
    if covered:
        notes.append(f"game/.godot 缓存 {len(files)} 个文件 {cache_kb:.0f} KB —— 已被 .gitignore 排除，"
                     f"git 不会提交；但**打包 zip 时别带上它**")
    else:
        problems.append(f"不该提交的缓存目录（且未被 .gitignore 排除）: {junk.relative_to(ROOT)}")
if not gitignored:
    notes.append("注意：game/.gitignore 不存在或为空")

# 3. 体积
MAX_KB = 5 * 1024
for f in ROOT.rglob("*"):
    if f.is_file():
        kb = f.stat().st_size / 1024
        if kb > MAX_KB:
            problems.append(f"文件过大 {kb:.0f} KB: {f.relative_to(ROOT)}")

# 4. Markdown 链接
LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
for md in ROOT.rglob("*.md"):
    for m in LINK_RE.finditer(md.read_text(encoding="utf-8")):
        target = m.group(1).strip()
        if target.startswith(("http://", "https://", "#")):
            continue
        target = target.split("#")[0]
        if not target:
            continue
        # 从仓库根和 md 所在目录各试一次（README 里的链接是相对仓库根的）
        cand = [(md.parent / target), (ROOT / target)]
        if not any(c.exists() for c in cand):
            problems.append(f"{md.relative_to(ROOT)}: 断链 -> {target}")

# 5. 敏感信息与绝对路径
ABS_WIN = re.compile(r"[A-Za-z]:\\\\?Users\\\\?[^\\\s]+", re.IGNORECASE)
SECRET = re.compile(r"(api[_-]?key|secret|password|passwd|bearer\s+[a-z0-9]{10,}|sk-[a-z0-9]{16,})", re.IGNORECASE)
TEXT_EXT = {".md", ".gd", ".tscn", ".godot", ".cfg", ".svg", ".import", ".uid", ".gitignore", ""}
for f in ROOT.rglob("*"):
    if not f.is_file() or f.suffix.lower() not in TEXT_EXT:
        continue
    try:
        text = f.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        continue
    for m in ABS_WIN.finditer(text):
        if "用户名" in m.group(0) or "<" in m.group(0):
            continue    # 文档里的占位符示例
        problems.append(f"{f.relative_to(ROOT)}: 出现本机绝对路径 -> {m.group(0)[:40]}")
    for m in SECRET.finditer(text):
        problems.append(f"{f.relative_to(ROOT)}: 疑似凭证关键字 -> {m.group(0)[:30]}")

# 统计
files = [f for f in ROOT.rglob("*") if f.is_file()]
total_kb = sum(f.stat().st_size for f in files) / 1024
notes.append(f"{len(files)} 个文件，共 {total_kb:.0f} KB")
notes.append(f"素材: {', '.join(sorted(p.name for p in (ROOT / '素材').glob('*'))) if (ROOT / '素材').exists() else '无'}")

print("=== 提交前自查 ===")
for n in notes:
    print("  ·", n)
if problems:
    print(f"\n✗ 发现 {len(problems)} 个问题:")
    for p in problems:
        print("   -", p)
    sys.exit(1)
print("\n✓ 检查通过：结构齐全、无断链、无缓存目录、无凭证、无本机绝对路径")
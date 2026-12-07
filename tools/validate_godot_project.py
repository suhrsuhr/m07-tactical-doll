"""静态校验手写的 Godot 4 项目。

本机没有引擎、也没有外网，无法 F5 试跑，所以用静态分析替代：
  1. project.godot 结构与主场景/图标路径
  2. 场景文件的节点层级、parent 引用、Ext/SubResource 引用、load_steps
  3. 脚本里 $节点路径 能否在挂载它的场景里解析到
  4. 脚本用到的输入动作是否都在 project.godot 的 [input] 里定义
  5. GDScript 缩进/冒号卫生
  6. 平台关卡的跳跃可达性（用脚本里的速度参数算）
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
problems: list[str] = []
notes: list[str] = []

SECTION_RE = re.compile(r"^\[(.+)\]\s*$")
ATTR_RE = re.compile(r'(\w+)=("([^"]*)"|\[([^\]]*)\])')

KNOWN_TYPES = {
    "Node", "Node2D", "CanvasLayer", "Camera2D", "CharacterBody2D", "StaticBody2D",
    "AnimatableBody2D", "Area2D", "CollisionShape2D", "ColorRect", "Label", "Control",
    "Sprite2D", "Polygon2D", "Line2D", "Timer", "AudioStreamPlayer", "AudioStreamPlayer2D",
    "AnimationPlayer", "Parallax2D", "ParallaxLayer", "Marker2D", "Shape2D",
    "ProgressBar", "Button", "Panel", "RichTextLabel", "TextureRect", "NinePatchRect",
    # 容器类：成就面板的格子是 GridContainer + VBox/HBox 在代码里搭的
    "GridContainer", "VBoxContainer", "HBoxContainer", "MarginContainer", "ScrollContainer",
}


def parse_scene(path: Path):
    header = ""
    ext: dict[str, dict] = {}
    sub: dict[str, dict] = {}
    nodes: list[dict] = []
    cur: dict | None = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith(";"):
            continue
        m = SECTION_RE.match(line)
        if m:
            body = m.group(1)
            cur = None
            if body.startswith("gd_scene"):
                header = body
                continue
            kind = body.split()[0]
            attrs = {}
            for k, _, vq, vb in ATTR_RE.findall(body):
                attrs[k] = vq or vb
            attrs["_kind"] = kind
            if kind == "ext_resource":
                ext[attrs["id"]] = attrs
            elif kind == "sub_resource":
                attrs["_props"] = {}
                sub[attrs["id"]] = attrs
                cur = attrs
            elif kind == "node":
                attrs["_props"] = {}
                nodes.append(attrs)
                cur = attrs
            continue
        # 节点段里的属性行，例如 position = Vector2(380, 100)
        if cur is not None and "=" in line:
            key, _, value = line.partition("=")
            cur["_props"][key.strip()] = value.strip()
    return header, ext, sub, nodes


def build_paths(nodes: list[dict]) -> dict[str, dict]:
    """返回 场景内相对路径 -> 节点属性。Godot 里 parent 是相对根节点的路径，根节点记作 "."。"""
    if not nodes:
        return {}
    out: dict[str, dict] = {}
    for n in nodes:
        parent = n.get("parent")
        if parent is None:
            p = "."
        elif parent == ".":
            p = n["name"]
        else:
            p = f"{parent}/{n['name']}"
        n["_path"] = p
        if p in out:
            problems.append(f"重复节点路径: {p}")
        out[p] = n
    return out


def scene_script_paths(scene: Path):
    """yield (节点绝对路径, 脚本相对路径)"""
    header, ext, sub, nodes = parse_scene(scene)
    if not nodes:
        return
    paths = build_paths(nodes)

    text = scene.read_text(encoding="utf-8")
    current = None
    for raw in text.splitlines():
        line = raw.strip()
        m = SECTION_RE.match(line)
        if m and m.group(1).startswith("node "):
            attrs = {}
            for k, _, vq, vb in ATTR_RE.findall(m.group(1)):
                attrs[k] = vq or vb
            parent = attrs.get("parent")
            if parent is None:
                current = "."
            elif parent == ".":
                current = attrs.get("name")
            else:
                current = f"{parent}/{attrs.get('name')}"
            continue
        ms = re.match(r'script\s*=\s*ExtResource\("([^"]+)"\)', line)
        if ms and current and ms.group(1) in ext:
            yield current, ext[ms.group(1)]["path"].replace("res://", ""), paths


def check_scene(scene: Path):
    rel = scene.name
    header, ext, sub, nodes = parse_scene(scene)
    m = re.search(r"load_steps=(\d+)", header)
    if m and int(m.group(1)) != len(ext) + len(sub) + 1:
        problems.append(f"{rel}: load_steps={m.group(1)}，实际应为 {len(ext) + len(sub) + 1}")

    for e in ext.values():
        target = ROOT / e["path"].replace("res://", "")
        if not target.exists():
            problems.append(f"{rel}: 引用的文件不存在 {e['path']}")
            continue
        if e["type"] == "PackedScene" and target.suffix != ".tscn":
            problems.append(f"{rel}: {e['path']} 声明为 PackedScene 但不是 .tscn")
        if e["type"] == "Script" and target.suffix != ".gd":
            problems.append(f"{rel}: {e['path']} 声明为 Script 但不是 .gd")

    paths = build_paths(nodes)
    if len([n for n in nodes if "parent" not in n]) != 1:
        problems.append(f"{rel}: 根节点数量不为 1")

    text = scene.read_text(encoding="utf-8")
    for rid in set(re.findall(r'ExtResource\("([^"]+)"\)', text)):
        if rid not in ext:
            problems.append(f'{rel}: 引用了未定义的 ExtResource("{rid}")')
    for rid in set(re.findall(r'SubResource\("([^"]+)"\)', text)):
        if rid not in sub:
            problems.append(f'{rel}: 引用了未定义的 SubResource("{rid}")')

    for n in nodes:
        t = n.get("type")
        if t and t not in KNOWN_TYPES:
            notes.append(f"{rel}: 节点类型 {t} 不在白名单，需人工确认")
        p = n.get("parent")
        n["_exists"] = True
    # parent 必须已定义
    seen: set[str] = set()
    for n in nodes:
        p = n.get("parent")
        if p and p != ".":
            # parent 是绝对路径形式（Godot 里 parent 相对根）
            if p not in seen:
                problems.append(f"{rel}: 节点 {n['name']} 的 parent={p} 在之前未定义")
        seen.add(n["_path"])
    return paths


def hms(sec: float) -> str:
    return f"{sec:.2f}s"


def main() -> int:
    project = ROOT / "project.godot"
    if not project.exists():
        print("找不到 project.godot")
        return 2
    proj = project.read_text(encoding="utf-8")

    if "config_version=5" not in proj:
        problems.append("project.godot 缺少 config_version=5")

    m = re.search(r'run/main_scene="res://([^"]+)"', proj)
    if not m:
        problems.append("project.godot 缺少 run/main_scene")
    elif not (ROOT / m.group(1)).exists():
        problems.append(f"主场景不存在: {m.group(1)}")

    m = re.search(r'config/icon="res://([^"]+)"', proj)
    if m and not (ROOT / m.group(1)).exists():
        problems.append(f"图标不存在: {m.group(1)}")

    # ---- 输入动作 ----
    idx = proj.find("[input]")
    input_block = proj[idx:] if idx >= 0 else ""
    actions = set(re.findall(r"^(\w+)=\{", input_block, flags=re.MULTILINE))
    notes.append(f"输入动作: {sorted(actions)}")
    if not actions:
        problems.append("[input] 段没有动作定义")
    for a in actions:
        blk = re.search(rf"^{a}=\{{(.*?)\n\}}", input_block, flags=re.MULTILINE | re.DOTALL)
        if blk and "Object(InputEventKey" not in blk.group(1):
            problems.append(f"输入动作 {a} 没有绑定任何按键")
        if blk:
            for val in re.findall(r'"physical_keycode":(\d+)', blk.group(1)):
                if not (32 <= int(val) <= 126 or 4194304 <= int(val) <= 4194350):
                    problems.append(f"输入动作 {a} 的 physical_keycode={val} 不在合法范围")
            if len(re.findall(r'"physical_keycode"', blk.group(1))) != blk.group(1).count("Object("):
                problems.append(f"输入动作 {a} 里有事件没写 physical_keycode")

    # ---- 场景 ----
    scenes = sorted(ROOT.rglob("*.tscn"))
    if not scenes:
        problems.append("没有任何 .tscn 场景")
    path_maps = {s: check_scene(s) for s in scenes}

    # ---- 脚本 $路径 ----
    for scene in scenes:
        for node_path, script_rel, _paths in scene_script_paths(scene):
            sf = ROOT / script_rel
            if not sf.exists():
                continue
            src = sf.read_text(encoding="utf-8")
            for ref in set(re.findall(r'\$([A-Za-z0-9_/]+)', src)):
                target = ref if node_path == "." else f"{node_path}/{ref}"
                if target not in path_maps[scene]:
                    problems.append(
                        f"{script_rel}: ${ref} 在 {scene.name} 中解析为「{target}」，没有这个节点"
                    )

    # ---- GDScript 卫生 + 输入动作存在性 ----
    declared_classes: dict[str, str] = {}
    for gd in sorted(ROOT.rglob("*.gd")):
        src = gd.read_text(encoding="utf-8")
        for m in re.finditer(r"^class_name\s+(\w+)", src, flags=re.MULTILINE):
            declared_classes[m.group(1)] = str(gd.relative_to(ROOT))

    # 引擎自带类型（出现在 `as X` / 类型标注里不算错）
    ENGINE_TYPES = {
        "Area2D", "CharacterBody2D", "Node2D", "Node", "Control", "Resource", "Object",
        "CollisionShape2D", "CircleShape2D", "RectangleShape2D", "Shape2D", "ColorRect",
        "Label", "Button", "Panel", "ProgressBar", "CanvasLayer", "Camera2D",
        "PackedScene", "Sprite2D", "Timer", "AudioStreamPlayer", "Tween", "AnimatableBody2D",
        "StaticBody2D", "Line2D", "Polygon2D", "Marker2D", "CanvasItem", "Font", "StyleBoxFlat",
        "GridContainer", "VBoxContainer", "HBoxContainer", "TextServer", "Tween",
        "HSlider", "Gradient", "GradientTexture2D", "TextureRect", "Range",
        "AudioStreamWAV",
        "Vector2", "Vector2i", "Rect2", "Color", "InputEvent", "InputEventKey",
        "InputEventMouseButton", "InputEventAction",
    }
    # 引擎内置的 ui_* 动作：不必在 project.godot 里再声明一遍
    BUILTIN_ACTIONS = {"ui_accept", "ui_cancel", "ui_up", "ui_down", "ui_left", "ui_right"}

    for gd in sorted(ROOT.rglob("*.gd")):
        src = gd.read_text(encoding="utf-8")
        rel = gd.relative_to(ROOT)
        # preload 的路径必须存在
        for p in re.findall(r'preload\("res://([^"]+)"\)', src):
            if not (ROOT / p).exists():
                problems.append(f"{rel}: preload 了不存在的文件 res://{p}")
        # `as 某类` 里的类必须已声明（或引擎自带）
        for name in re.findall(r"\bas\s+([A-Z]\w+)", src):
            if name not in ENGINE_TYPES and name not in declared_classes:
                problems.append(f"{rel}: 使用了未声明的类名 {name}（class_name 拼错？）")
        for i, line in enumerate(src.splitlines(), 1):
            if line.startswith(" ") and line.strip():
                problems.append(f"{rel}:{i}: 用空格缩进（Godot 里 Tab/空格混用会报错）")
            s = line.strip()
            if re.match(r"^(func |if |elif |else|for |while |match |class )", s) and not s.endswith(":"):
                if s.endswith(",") or s.endswith("(") or s.endswith("\\"):
                    continue   # 多行签名的续行，不是块语句
                problems.append(f"{rel}:{i}: 块语句缺冒号 -> {s[:40]}")
        used: set[str] = set()
        used.update(re.findall(r'is_action(?:_just)?_(?:pressed|released)\("([^"]+)"\)', src))
        for a, b in re.findall(r'get_axis\("([^"]+)",\s*"([^"]+)"\)', src):
            used.update([a, b])
        for a in sorted(used):
            if a not in actions and a not in BUILTIN_ACTIONS:
                problems.append(f"{rel}: 使用未定义输入动作 \"{a}\"")

    # ---- 跳跃可达性（用 player.gd 的参数）----
    pg = ROOT / "scripts" / "player.gd"
    surface_report = []
    if pg.exists():
        src = pg.read_text(encoding="utf-8")

        def num(name: str) -> float:
            m = re.search(rf"@export var {name}: float = (-?[\d.]+)", src)
            return float(m.group(1)) if m else float("nan")

        speed, jump_v, gravity = num("move_speed"), num("jump_velocity"), num("gravity")
        if all(x == x for x in (speed, jump_v, gravity)):
            max_h = jump_v ** 2 / (2 * gravity)
            air = 2 * abs(jump_v) / gravity
            reach = speed * air
            notes.append(
                f"跳跃能力: 最高 {max_h:.0f}px，滞空 {hms(air)}，单次跳跃水平距离 {reach:.0f}px"
            )
            main_scene = ROOT / "scenes" / "main.tscn"
            if main_scene.exists():
                _h, ext, sub, nodes = parse_scene(main_scene)
                paths = build_paths(nodes)
                # 收集 StaticBody2D 的 x 区间与顶面高度
                for p, n in paths.items():
                    if n.get("type") != "StaticBody2D":
                        continue
                    shape_id = None
                    for cp, cn in paths.items():
                        if cp.startswith(p + "/") and cn.get("type") == "CollisionShape2D":
                            shape_id = cn.get("_props", {}).get("shape")
                    size = None
                    if shape_id:
                        m2 = re.search(r'SubResource\("([^"]+)"\)', shape_id)
                        if m2 and m2.group(1) in sub:
                            sz = sub[m2.group(1)].get("_props", {}).get("size", "")
                            mm = re.match(r"Vector2\(([\d.]+), ([\d.]+)\)", sz)
                            if mm:
                                size = (float(mm.group(1)), float(mm.group(2)))
                    pos = n.get("_props", {}).get("position", "")
                    mp = re.match(r"Vector2\((-?[\d.]+), (-?[\d.]+)\)", pos)
                    if not (size and mp):
                        continue
                    cx, cy = float(mp.group(1)), float(mp.group(2))
                    w, h = size
                    surface_report.append(
                        (n["name"], cx - w / 2, cx + w / 2, cy - h / 2)
                    )

    print("=== 检查报告 ===")
    for n in notes:
        print("  ·", n)

    if surface_report:
        print("\n关卡可站立面（从左到右）:")
        for name, x0, x1, top in sorted(surface_report, key=lambda r: r[1]):
            print(f"  {name:<11} x: {x0:>7.0f} → {x1:>7.0f}   顶面 y = {top:>6.0f}")

    if problems:
        print(f"\n✗ 发现 {len(problems)} 个问题:")
        for p in problems:
            print("   -", p)
        return 1

    print("\n✓ 全部检查通过")
    return 0


if __name__ == "__main__":
    import contextlib
    import io

    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        code = main()
    text = buf.getvalue()
    if len(sys.argv) > 2:
        Path(sys.argv[2]).write_text(text, encoding="utf-8")
    else:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stdout.write(text)
    sys.exit(code)
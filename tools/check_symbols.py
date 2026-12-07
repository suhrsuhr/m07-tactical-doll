"""跨脚本符号检查：验证「对象.成员」的调用真的存在。

没有引擎就做不了真编译，但 90% 的低级错误是引用对不上：
  player.add_weapon(...) 写得对，但 player.gd 里叫 add_weapons
  hud.show_death(...) 参数对了，但 hud.gd 里没这个函数
这里用「带类型标注的字段 + class_name 注册表」把它们对出来。
"""
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()

FUNC_RE = re.compile(r"^func\s+(\w+)\s*\(", re.MULTILINE)
VAR_RE = re.compile(r"^var\s+(\w+)\s*(?::\s*([\w\[\]]+))?", re.MULTILINE)
SIGNAL_RE = re.compile(r"^signal\s+(\w+)", re.MULTILINE)
CONST_RE = re.compile(r"^const\s+(\w+)", re.MULTILINE)
CLASS_RE = re.compile(r"^class_name\s+(\w+)", re.MULTILINE)

# 引擎侧成员：出现在我们脚本里就当合法，不做检查
ENGINE_MEMBERS = {
    "global_position", "position", "rotation", "velocity", "size", "color", "text",
    "visible", "value", "max_value", "shape", "radius", "queue_free", "is_instance_valid",
    "get_tree", "is_in_group", "add_to_group", "move_and_slide", "emit", "connect",
    "instantiate", "duplicate", "clamp", "length", "normalized", "angle", "distance_to",
    "randf", "randi_range", "randf_range", "randomize", "instantiate", "preload",
    "is_action_just_pressed", "is_action_pressed", "get_vector", "is_playing",
    "call_deferred", "call", "set_deferred", "emit_signal",
    "tween_property", "create_tween", "play", "stop", "set_value", "get_value",
    "reload_current_scene", "current_scene", "load", "save", "OK", "now", "print",
}

def strip_noise(src: str) -> str:
    """去掉注释和字符串字面量，避免把 'game.gd'、'player.tscn' 当成成员引用。"""
    src = re.sub(r"#.*", "", src)
    src = re.sub(r'"(?:\\.|[^"\\])*"', '""', src)
    return src


def split_top_level(text: str) -> list[str]:
    """按顶层逗号切分参数，忽略括号/方括号/花括号内部的逗号。"""
    parts, depth, cur = [], 0, []
    for ch in text:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        if ch == "," and depth == 0:
            parts.append("".join(cur).strip())
            cur = []
            continue
        cur.append(ch)
    if "".join(cur).strip():
        parts.append("".join(cur).strip())
    return parts


def func_arity(clean: str) -> dict[str, tuple[int, int]]:
    """函数名 -> (最少参数, 最多参数)。带默认值的参数算可选。"""
    out: dict[str, tuple[int, int]] = {}
    # 匹配多行签名：func name(...)
    for m in re.finditer(r"^func\s+(\w+)\s*\(((?:[^()]|\([^()]*\))*)\)", clean, re.MULTILINE):
        name = m.group(1)
        args = [a for a in split_top_level(m.group(2)) if a]
        required = len([a for a in args if "=" not in a])
        out[name] = (required, len(args))
    return out


def call_args(clean: str, owner: str, method: str) -> list[list[str]]:
    """收集 owner.method( ... ) 的实参列表。"""
    results = []
    pattern = re.compile(rf"\b{re.escape(owner)}\.{re.escape(method)}\s*\(")
    for m in pattern.finditer(clean):
        start = m.end()
        depth = 1
        i = start
        while i < len(clean) and depth > 0:
            if clean[i] == "(":
                depth += 1
            elif clean[i] == ")":
                depth -= 1
            i += 1
        results.append([a for a in split_top_level(clean[start:i - 1]) if a])
    return results


scripts: dict[str, dict] = {}
by_class: dict[str, str] = {}

for gd in sorted(ROOT.rglob("*.gd")):
    src = gd.read_text(encoding="utf-8")
    rel = gd.relative_to(ROOT).as_posix()   # 统一用正斜杠，否则 Windows 上字典查不到 → 静默跳过
    clean = strip_noise(src)
    members = set()
    members.update(FUNC_RE.findall(clean))
    members.update(m[0] for m in VAR_RE.findall(clean))
    members.update(SIGNAL_RE.findall(clean))
    members.update(CONST_RE.findall(clean))
    m = CLASS_RE.search(clean)
    entry = {
        "path": rel,
        "src": clean,
        "members": members,
        "class_name": m.group(1) if m else None,
        "arity": func_arity(clean),
        # 带显式类型的字段：字段名 -> 类型名
        "typed_fields": {name: typ for name, typ in VAR_RE.findall(clean) if typ},
    }
    scripts[rel] = entry
    if m:
        by_class[m.group(1)] = rel

# 无类型但用法固定的字段：按赋值来源推断
INFER = {"game": "TDGame", "hud": "scripts/hud.gd"}

problems = []
checked = 0

BUILTIN_FIELD_TYPES = {
    "Array", "Dictionary", "String", "StringName", "int", "float", "bool", "Vector2",
    "Vector2i", "Color", "Rect2", "Node", "Node2D", "Control", "Resource", "PackedScene",
    "Sprite2D", "CanvasItem", "Label", "Button", "Panel", "ColorRect", "ProgressBar",
    "CollisionShape2D", "Area2D", "CharacterBody2D", "StaticBody2D", "Shape2D",
    "CircleShape2D", "Timer", "Tween", "Camera2D", "CanvasLayer",
    # 音频（音效池里用到的两个引擎类型）
    "AudioStreamPlayer", "AudioStream", "AudioStreamWAV",
    # 字体（伤害飘字用 ThemeDB.fallback_font 自己画字，不建 Label 节点）
    "Font",
}

for rel, entry in scripts.items():
    src = entry["src"]
    fields = dict(entry["typed_fields"])
    # 推断：var game = null -> TDGame，var hud = null -> hud.gd
    for name, cls in INFER.items():
        if re.search(rf"^var\s+{name}\s*=\s*null", src, re.MULTILINE):
            fields[name] = by_class.get(cls, cls)

    for field_name, type_name in fields.items():
        if type_name in BUILTIN_FIELD_TYPES:
            continue
        target_rel = by_class.get(type_name, type_name)
        target = scripts.get(target_rel)
        if target is None:
            problems.append(f"{rel}: 字段 {field_name} 的类型 {type_name} 找不到对应脚本")
            continue
        for member in set(re.findall(rf"\b{re.escape(field_name)}\.(\w+)", src)):
            if member in ENGINE_MEMBERS:
                continue
            checked += 1
            if member not in target["members"]:
                problems.append(
                    f"{rel}: {field_name}.{member} —— {target_rel} 里没有这个成员"
                )
                continue
            # 再查参数个数
            arity = target["arity"].get(member)
            if arity is None:
                continue
            lo, hi = arity
            for args in call_args(src, field_name, member):
                checked += 1
                if not (lo <= len(args) <= hi):
                    problems.append(
                        f"{rel}: {field_name}.{member}() 传了 {len(args)} 个参数，"
                        f"但 {target_rel} 里定义的是 {lo}~{hi} 个"
                    )

print(f"已检查 {checked} 处跨对象成员引用")
if problems:
    print(f"\n发现 {len(problems)} 个问题:")
    for p in sorted(set(problems)):
        print("  -", p)
    sys.exit(1)
print("OK: 所有跨对象引用都能对上")
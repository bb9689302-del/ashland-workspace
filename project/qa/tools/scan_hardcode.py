#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S0 数据分离 · 硬编码数值重扫器（离线，只读）。

用法：python scan_hardcode.py <godot_root> [out_json]
规则与 tests/data_separation_test.gd 的 Gate 扫描保持同一口径：
  · 扫描面：<godot_root>/**/*.gd，排除路径含 /tests/ 的文件
  · 逐行去掉注释后，屏蔽字符串字面量、Color()/Vector2()/Rect2()/preload()/res:// 片段
  · 数值字面量：浮点（含小数点）或 ≥2 位整数；前后不得紧邻字母/数字/下划线/点
  · 同行注释含 "whitelist:" → 记为 whitelist_mark=true（门禁视为已入册）
输出：每个命中 {file, line, col, literal, symbol, code, whitelist_mark}
"""
import json
import os
import re
import sys

NUM_RE = re.compile(r"(?<![A-Za-z0-9_.])(\d+\.\d+|\d{2,})(?![A-Za-z0-9_.])")
EXCL_CALLS = ("Color(", "Vector2(", "Rect2(", "preload(", "res://")
DECL_RE = re.compile(r"^\s*(?:static\s+)?(?:const|var)\s+([A-Za-z_]\w*)")
FUNC_RE = re.compile(r"^\s*(?:static\s+)?func\s+([A-Za-z_]\w*)")


def strip_comment(line: str):
    """返回 (code, comment)；注释 = 不在字符串内的首个 # 之后。"""
    out = []
    quote = ""
    i = 0
    while i < len(line):
        ch = line[i]
        if quote:
            out.append(ch)
            if ch == "\\" and i + 1 < len(line):
                out.append(line[i + 1])
                i += 2
                continue
            if ch == quote:
                quote = ""
        else:
            if ch == '"' or ch == "'":
                quote = ch
                out.append(ch)
            elif ch == "#":
                return "".join(out), line[i:]
            else:
                out.append(ch)
        i += 1
    return "".join(out), ""


def blank_strings(code: str) -> str:
    """把字符串字面量内容替换为空格（保留引号，长度不变）。"""
    res = []
    quote = ""
    i = 0
    while i < len(code):
        ch = code[i]
        if quote:
            if ch == "\\" and i + 1 < len(code):
                res.append("  ")
                i += 2
                continue
            if ch == quote:
                res.append(ch)
                quote = ""
            else:
                res.append(" ")
        else:
            if ch == '"' or ch == "'":
                quote = ch
            res.append(ch)
        i += 1
    return "".join(res)


def blank_excl_calls(code: str) -> str:
    """把 Color(...)/Vector2(...)/Rect2(...)/preload(...) 括号内内容清空（保留等长）。"""
    chars = list(code)
    for key in EXCL_CALLS:
        start = 0
        while True:
            idx = code.find(key, start)
            if idx < 0:
                break
            start = idx + len(key)
            if key == "res://":
                # res:// 到引号结束
                j = idx
                while j < len(chars) and chars[j] not in "\"'":
                    j += 1
                k = j + 1
                while k < len(chars) and chars[k] not in "\"'":
                    k += 1
                for p in range(idx, min(k, len(chars))):
                    chars[p] = " "
                continue
            depth = 0
            j = idx + len(key) - 1
            while j < len(chars):
                if chars[j] == "(":
                    depth += 1
                elif chars[j] == ")":
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            for p in range(idx, min(j + 1, len(chars))):
                chars[p] = " "
    return "".join(chars)


def scan(godot_root: str, include_tests: bool = False):
    hits = []
    files = []
    for base, dirs, names in os.walk(godot_root):
        dirs.sort()
        for n in sorted(names):
            if not n.endswith(".gd"):
                continue
            full = os.path.join(base, n)
            rel = os.path.relpath(full, godot_root).replace("\\", "/")
            if (not include_tests) and ("/tests/" in ("/" + rel)):
                continue
            files.append(rel)
            with open(full, "r", encoding="utf-8", errors="replace") as f:
                lines = f.read().split("\n")
            cur_func = ""
            for i, raw in enumerate(lines, start=1):
                code, comment = strip_comment(raw)
                fm = FUNC_RE.match(code)
                if fm:
                    cur_func = fm.group(1) + "()"
                dm = DECL_RE.match(code)
                symbol = ""
                if dm:
                    symbol = dm.group(1)
                elif code.startswith("\t") or code.startswith(" "):
                    symbol = cur_func or "<top>"
                else:
                    symbol = "<top>"
                masked = blank_excl_calls(blank_strings(code))
                for m in NUM_RE.finditer(masked):
                    lit = m.group(1)
                    hits.append({
                        "file": rel,
                        "line": i,
                        "col": m.start() + 1,
                        "literal": lit,
                        "symbol": symbol,
                        "code": raw.strip(),
                        "whitelist_mark": ("whitelist:" in comment),
                    })
    return files, hits


if __name__ == "__main__":
    root = sys.argv[1] if len(sys.argv) > 1 else "project/godot"
    out = sys.argv[2] if len(sys.argv) > 2 else ""
    files, hits = scan(root)
    data = {"godot_root": root, "files_scanned": len(files), "hits": len(hits), "items": hits}
    if out:
        with open(out, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        print(f"files={len(files)} hits={len(hits)} -> {out}")
    else:
        for h in hits:
            print(f"{h['file']}:{h['line']}:{h['symbol']}:{h['literal']}  | {h['code']}")
        print(f"files={len(files)} hits={len(hits)}")
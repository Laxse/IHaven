#!/usr/bin/env python3
"""扫描源码里的中文本地化 key，同步 zh-Hans / zh-Hant / en 三份表。

约定（来自 README / ARCHITECTURE）：
- 中文原文就是 key；`Text("发现")` / `String(localized: "…")` / `.help("…")` 都算。
- zh-Hans 的 value == key（存在只为显式命中）。
- zh-Hant 的 value 由 opencc s2t 从 key 转换。
- en 缺失的 key 由人工补；本脚本只报告缺哪些，不编造英文。

用法：
  python3 scripts/sync-localizations.py --apply   同步 zh-Hans / zh-Hant，并列出 en 缺失项
  python3 scripts/sync-localizations.py           仅报告
"""
import argparse
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "Sources" / "IHavenApp"
RES = SRC / "Resources"
TABLES = {
    "zh-Hans": RES / "zh-Hans.lproj" / "Localizable.strings",
    "zh-Hant": RES / "zh-Hant.lproj" / "Localizable.strings",
    "en": RES / "en.lproj" / "Localizable.strings",
}
KEY_RE = re.compile(r'^"(?:[^"\\]|\\.)*"\s*=\s*(?:"(?:[^"\\]|\\.)*")\s*;$')
# 匹配源码里作为本地化 key 的中文字符串字面量。
# 保守做法：任何含汉字的 Swift 字符串字面量都视为候选（宁多勿漏，key 多不影响显示）。
LITERAL_RE = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
HAN_RE = re.compile(r"[\u4e00-\u9fff]")
# 明显不是 UI 文案的上下文：路径、URL、通知名、UserDefaults key、SQL、Swift 类型/方法名等。
SKIP_LINE = re.compile(
    r"(^\s*//|\.swift|\.lproj|https?://|/Users/|applicationSupport|ihaven\.|"
    r"SELECT |INSERT |UPDATE |DELETE |CREATE TABLE|fileURLWithPath|appendingPathComponent|"
    r"#\"|\"\"\(|\bUUID\b|\b Bundle\b|UserDefaults|kAXTrusted|URLSession)"
)
SKIP_VALUE = re.compile(r"^[\w./:@#%+\-=]*$")  # 纯 ASCII 标识符不算中文文案


def read_keys(path: pathlib.Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        m = re.match(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;$', line)
        if m:
            out[m.group(1)] = m.group(2)
    return out


def scan_source_keys() -> set[str]:
    keys: set[str] = set()
    for path in SRC.rglob("*.swift"):
        for line in path.read_text(encoding="utf-8").splitlines():
            if SKIP_LINE.search(line):
                continue
            for m in LITERAL_RE.finditer(line):
                raw = m.group(1)
                if "\\" in raw or not HAN_RE.search(raw):
                    continue
                if SKIP_VALUE.match(raw):
                    continue
                keys.add(raw)
    return keys


def write_table(path: pathlib.Path, pairs: dict[str, str]) -> None:
    lines = path.read_text(encoding="utf-8").splitlines()
    header_end = 0
    for i, line in enumerate(lines):
        if line.strip() == "*/":
            header_end = i + 1
            break
    head = lines[:header_end]
    entries = [f'"{k}" = "{v}";' for k, v in pairs.items()]
    path.write_text("\n".join(head) + "\n\n" + "\n".join(entries) + "\n", encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    args = ap.parse_args()

    existing = {lang: read_keys(p) for lang, p in TABLES.items()}
    source = scan_source_keys()

    missing_hans = source - existing["zh-Hans"].keys()
    missing_en = source - existing["en"].keys()

    print(f"[sync] 源码中文候选 key: {len(source)}")
    print(f"[sync] zh-Hans 缺失: {len(missing_hans)}")
    print(f"[sync] en 缺失: {len(missing_en)}")
    if missing_en:
        print("[sync] en 需人工补的 key:")
        for k in sorted(missing_en):
            print(f"  - {k}")

    if args.apply:
        try:
            import opencc

            conv = opencc.OpenCC("s2t")
        except ImportError:
            print("[sync] ERROR 需要 opencc-python-reimplemented: pip install opencc-python-reimplemented",
                  file=sys.stderr)
            return 1
        hans = dict(existing["zh-Hans"])
        hant = dict(existing["zh-Hant"])
        for k in sorted(missing_hans):
            hans[k] = k
            hant[k] = conv.convert(k)
        write_table(TABLES["zh-Hans"], hans)
        write_table(TABLES["zh-Hant"], hant)
        print(f"[sync] 已同步 zh-Hans={len(hans)} zh-Hant={len(hant)} en={len(existing['en'])}")
        print("[sync] 注意：en 表仍需人工补齐上述缺失 key 后才能过打包 key 数校验")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

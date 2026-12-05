#!/usr/bin/env python3
"""Checks Localization/<lang>.json against every L("…") key in Sources/.

  scripts/check-l10n.py            report missing keys and placeholder mismatches
  scripts/check-l10n.py --keys F   also write the key list (JSON array) to F

Korean (ko) is the source language: ko.json only needs the English-source keys
(CLI messages and the usage text). A "<key>|one" entry is the singular form, used
when a count argument is 1."""
import glob, json, re, sys, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGS = ["ko", "en", "ja", "zh-Hans", "zh-Hant", "es", "fr", "de"]
HANGUL = re.compile("[가-힣]")

def unescape(s):
    out, i = "", 0
    while i < len(s):
        if s[i] == "\\" and i + 1 < len(s):
            out += {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "'": "'"}.get(s[i + 1], "\\" + s[i + 1]); i += 2
        else:
            out += s[i]; i += 1
    return out

def keys():
    found = []
    for path in sorted(glob.glob(os.path.join(ROOT, "Sources/*.swift"))):
        text = open(path, encoding="utf-8").read()
        for m in re.finditer(r'\bL\("((?:[^"\\\n]|\\.)*)"', text):
            if "\\(" in m.group(1):
                sys.exit(f"interpolation inside L(): {path}: {m.group(1)}")
            k = unescape(m.group(1))
            if k not in found: found.append(k)
    cli = open(os.path.join(ROOT, "Sources/CLI.swift"), encoding="utf-8").read()
    start = cli.index('static let usage = """\n') + len('static let usage = """\n')
    end = cli.index('    """', start)
    found.append("\n".join(l[4:] if l.startswith("    ") else l for l in cli[start:end].split("\n")).rstrip("\n"))
    return found

def placeholders(s): return sorted(re.findall(r"\{\w+\}", s))

def main():
    ks = keys()
    if "--keys" in sys.argv:
        json.dump(ks, open(sys.argv[sys.argv.index("--keys") + 1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    ok = True
    for lang in LANGS:
        path = os.path.join(ROOT, f"Localization/{lang}.json")
        if not os.path.exists(path): print(f"{lang}: missing file"); ok = False; continue
        table = json.load(open(path, encoding="utf-8"))
        needed = [k for k in ks if lang != "ko" or not HANGUL.search(k)]
        missing = [k for k in needed if k not in table and k not in ("h", "D-day", "D-{days}", "D+{days}")]
        mismatch = [k for k in table if k in ks and placeholders(k) != placeholders(table[k])]
        mismatch += [k for k in table if k.endswith("|one") and not set(placeholders(table[k])) <= set(placeholders(k[:-4]))]
        stale = [k for k in table if k.removesuffix("|one") not in ks]
        korean = [k for k in table if lang != "ko" and HANGUL.search(table[k]) and "한국어" not in table[k]]
        for label, items in (("missing", missing), ("placeholder mismatch", mismatch), ("stale", stale), ("Korean left", korean)):
            for k in items: print(f"{lang}: {label}: {k[:70]!r}")
        ok &= not (missing or mismatch or korean)
        print(f"{lang}: {len(table)} entries, {len(missing)} missing")
    print(f"{len(ks)} keys")
    sys.exit(0 if ok else 1)

main()

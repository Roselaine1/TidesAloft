#!/usr/bin/env python3
"""Drop the unused names from the generated rule files' `local a, b = api.a, api.b` lines.

    python3 tools/trim_generated.py Campaigns.lua AIScripts.lua     (needs luacheck)

Campaigns.lua and AIScripts.lua were generated from Wargus with every mission builder taking
the whole API list, used or not. Run this after regenerating them: it asks luacheck which names
each line leaves unused and keeps only the rest. It changes nothing else.
"""
import re, subprocess, sys, collections

ALIAS = re.compile(r"^(\s*.*?local\s+)([\w\s,]+?)(\s*=\s*)((?:[\w.]+\s*,\s*)*[\w.]+)(\s*)$")

for path in sys.argv[1:]:
    out = subprocess.run(["luacheck", path, "--no-config", "--std", "lua51", "--no-global", "--codes",
                          "--only", "211", "--formatter", "plain", "-q"], capture_output=True, text=True).stdout
    unused = collections.defaultdict(set)
    for line in out.splitlines():
        m = re.match(r".+?:(\d+):\d+: \(W211\) unused variable '(\w+)'", line)
        if m:
            unused[int(m.group(1))].add(m.group(2))
    lines = open(path, encoding="utf-8", newline="").read().split("\n")
    changed = 0
    for n, names in unused.items():
        src = lines[n - 1]
        if re.match(r"^local ADDON, ns = \.\.\.\r?$", src) and "ADDON" in names:
            lines[n - 1] = src.replace("local ADDON, ns", "local _, ns", 1); changed += 1
            continue
        # the alias part sits after "build=function(...) " on the line: find "local <names> = <values>"
        m = re.search(r"local\s+([\w\s,]+?)\s*=\s*((?:[\w.]+\s*,\s*)*[\w.]+)(?=\s*$|\r$)", src)
        if not m:
            continue
        keys = [k.strip() for k in m.group(1).split(",")]
        vals = [v.strip() for v in m.group(2).split(",")]
        if len(keys) != len(vals):
            continue
        keep = [(k, v) for k, v in zip(keys, vals) if k not in names]
        new = ("local %s = %s" % (", ".join(k for k, _ in keep), ", ".join(v for _, v in keep))) if keep else ""
        lines[n - 1] = (src[:m.start()] + new + src[m.end():]).rstrip(" ") + ("\r" if src.endswith("\r") else "")
        if lines[n - 1].strip() == "":
            lines[n - 1] = None
        changed += 1
    open(path, "w", encoding="utf-8", newline="").write("\n".join(l for l in lines if l is not None))
    print("%s: %d lines trimmed" % (path, changed))

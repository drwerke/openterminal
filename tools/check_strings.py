#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Controlla le traduzioni: sintassi, stesse chiavi ovunque, segnaposto uguali, chiavi usate dal codice,
lunghezza delle scritte che stanno in spazi stretti (schermo da 320 punti)."""
import glob
import re
import sys

LANGS = ("en", "it", "de", "fr", "es")
LINE = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";$')
HOLDER = re.compile(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:hh|h|ll|l|z)?[@diouxXfsc%]")
# massimo di caratteri: righe delle impostazioni, scelte, pulsanti degli avvisi
LIMITS = {"Keep screen on": 22, "About and licenses": 24, "Scrollback lines": 20, "Text size": 18, "Paste": 10,
          "Cancel": 12, "Close": 12, "Settings": 14, "Process completed": 30, "Tap to close.": 30}

errors = []
tables = {}
for lang in LANGS:
    path = f"res/{lang}.lproj/Localizable.strings"
    table = tables[lang] = {}
    text = re.sub(r"/\*.*?\*/", "", open(path, encoding="utf-8").read(), flags=re.S)
    for n, line in enumerate(text.splitlines(), 1):
        if not line.strip():
            continue
        m = LINE.match(line.strip())
        if not m:
            errors.append(f"{path}: invalid line {line!r}")
        elif m[1] in table:
            errors.append(f"{path}: duplicate key {m[1]!r}")
        else:
            table[m[1]] = m[2]

used = set()
for path in glob.glob("app/*.m"):
    used.update(re.findall(r'\bL\(@"((?:[^"\\]|\\.)*)"\)', open(path, encoding="utf-8").read()))
used.update(re.findall(r'ANSI_\w+, "(\w+)"', open("app/OTSettings.m", encoding="utf-8").read()))

en = tables["en"]
for key in sorted(used - set(en)):
    errors.append(f"en: missing key used by the code: {key!r}")
for key in sorted(set(en) - used):
    errors.append(f"en: unused key {key!r}")
for lang in LANGS:
    t = tables[lang]
    errors += [f"{lang}: missing {k!r}" for k in sorted(set(en) - set(t))]
    errors += [f"{lang}: extra {k!r}" for k in sorted(set(t) - set(en))]
    for k, v in t.items():
        if sorted(HOLDER.findall(k)) != sorted(HOLDER.findall(v)):
            errors.append(f"{lang}: placeholders differ in {k!r}")
        if not v:
            errors.append(f"{lang}: empty {k!r}")
        if len(v) > LIMITS.get(k, 200):
            errors.append(f"{lang}: {k!r} longer than {LIMITS[k]}: {v!r}")

print("\n".join(errors) if errors else f"strings: {len(en)} keys in {len(LANGS)} languages, ok")
sys.exit(1 if errors else 0)

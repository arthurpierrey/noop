#!/usr/bin/env python3
"""Show the app as "Snoop" while the code keeps upstream's "NOOP" string keys.

This fork is called Snoop, but its string keys are the English sentences upstream writes. Renaming the
keys would conflict with every merge from upstream, so only the displayed VALUES change: a translation
that says NOOP says Snoop, and a key with no English value gets one.

Run it after merging upstream; `--check` only reports. `Tools/test_snoop_display_name.py` runs the check.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOGS = [
    "Strand/Resources/Localizable.xcstrings",
    "NOOPWatch/Localizable.xcstrings",
    "NOOPWatchComplications/Localizable.xcstrings",
]

# Sentences about the upstream project itself: its releases, repository, contributors, test hardware and
# donations. Those stay NOOP, because saying Snoop there would be untrue.
UPSTREAM = re.compile(
    r"NOOP project or its contributors"
    r"|the NOOP repository"
    r"|^NOOP %@ is available$"
    r"|if you added NOOP's source"
    r"|NOOP's own hardware"
    r"|^Support NOOP"
    r"|^Enjoying NOOP\?$"
    r"|^NOOP is free and always will be"
    r"|^A WHOOP membership runs"
)


VALUE = re.compile(r'("value"\s*:\s*)("(?:[^"\\]|\\.)*")')
SPACE = re.compile(r"\s*")
DECODER = json.JSONDecoder()


def entries(text):
    """Yield (key, start, end) for each string, where text[start:end] is its JSON object.

    The catalogues mix several layouts, so they are edited in place: reserialising one would rewrite
    most of its lines and turn every merge from upstream into a conflict.
    """
    pos = SPACE.match(text, text.index("{", text.index('"strings"')) + 1).end()
    while text[pos] != "}":
        key, pos = DECODER.raw_decode(text, pos)
        pos = SPACE.match(text, pos).end() + 1  # the colon
        start = SPACE.match(text, pos).end()
        _, end = DECODER.raw_decode(text, start)
        yield key, start, end
        pos = SPACE.match(text, end).end()
        if text[pos] == ",":
            pos = SPACE.match(text, pos + 1).end()


def add_english(entry, key):
    unit = json.dumps({"stringUnit": {"state": "translated", "value": key}}, ensure_ascii=False)
    parsed = json.loads(entry)
    if "localizations" in parsed:
        comma = "," if parsed["localizations"] else ""
        return re.sub(r'("localizations"\s*:\s*\{)', lambda m: f'{m[1]}\n        "en": {unit}{comma}', entry, count=1)
    comma = "," if parsed else ""
    return f'{{\n      "localizations": {{\n        "en": {unit}\n      }}{comma}' + entry[1:]


def apply(text):
    """Return the catalogue with the new name, and how many values changed."""
    out, last, changed = [], 0, 0
    for key, start, end in entries(text):
        if UPSTREAM.search(key):
            continue
        entry = text[start:end]
        if "NOOP" in key and "en" not in json.loads(entry).get("localizations", {}):
            entry = add_english(entry, key)
        entry = VALUE.sub(lambda m: m[1] + m[2].replace("NOOP", "Snoop"), entry)
        if entry != text[start:end]:
            changed += 1
            out += [text[last:start], entry]
            last = end
    return "".join(out) + text[last:], changed


def main(argv):
    check = "--check" in argv
    total = 0
    for name in CATALOGS:
        path = ROOT / name
        text = path.read_text(encoding="utf-8")
        renamed, changed = apply(text)
        total += changed
        if changed and not check:
            path.write_text(renamed, encoding="utf-8")
        print(f"{name}: {changed} string(s) {'still say NOOP' if check else 'renamed'}")
    return 1 if check and total else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

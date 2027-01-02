#!/usr/bin/env python3
"""Gives every text that exists only in some languages its English words in the others.

Without an entry, iOS and tvOS show the text's internal key ("phone.welcome.start").
The filled entries are marked needs_review, so they are easy to find and translate.
Run after adding an English text: python3 Scripts/xcstrings_fill.py
"""
import copy, json

PATH = "Sodalite/Localizable.xcstrings"


def main():
    text = open(PATH, encoding="utf-8").read()
    catalog = json.loads(text)

    def write(value):
        out = json.dumps(value, ensure_ascii=False, indent=2, separators=(",", " : "))
        return out.replace(" : {}", " : {\n\n    }")

    assert write(catalog) == text.rstrip("\n"), "the file has a layout this script would change"
    strings = catalog["strings"]
    languages = {l for s in strings.values() for l in s.get("localizations", {})}

    def mark(node):
        if isinstance(node, dict):
            if "stringUnit" in node:
                node["stringUnit"]["state"] = "needs_review"
            for child in node.values():
                mark(child)

    filled = 0
    for entry in strings.values():
        have = entry.get("localizations", {})
        if "en" not in have:
            continue
        for language in languages - set(have):
            have[language] = copy.deepcopy(have["en"])
            mark(have[language])
            filled += 1
        entry["localizations"] = dict(sorted(have.items(), key=lambda i: i[0].lower()))
    open(PATH, "w", encoding="utf-8").write(write(catalog) + text[len(text.rstrip("\n")):])
    print(filled, "filled")


main()

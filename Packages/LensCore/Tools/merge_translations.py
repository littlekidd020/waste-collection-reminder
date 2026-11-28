#!/usr/bin/env python3
"""Merges translations into catalog.json without reordering it.

    python3 Tools/merge_translations.py <translations.json> [--catalog path] [--dry-run]

The input is { "<key>": { "zh-Hans": ..., "mi": ..., "ko": ..., "hi": ... } }. English is never changed: an "en"
value in the input is ignored. Reports keys it did not find in the catalogue, keys with a language missing or
empty, and catalogue keys the input does not cover. Exits 1 if anything is missing or unknown, after merging what
it could (unless --dry-run).
"""
import json, sys
from collections import OrderedDict
from pathlib import Path

LANGUAGES = ["zh-Hans", "mi", "ko", "hi"]
DEFAULT = Path(__file__).resolve().parent.parent / "Sources" / "LensCore" / "Resources" / "catalog.json"

def main():
    args = sys.argv[1:]
    if not args or args[0].startswith("-"):
        sys.exit(__doc__)
    source = Path(args[0])
    catalog_path = Path(args[args.index("--catalog") + 1]) if "--catalog" in args else DEFAULT
    dry = "--dry-run" in args

    catalog = json.loads(catalog_path.read_text(encoding="utf-8"), object_pairs_hook=OrderedDict)
    incoming = json.loads(source.read_text(encoding="utf-8"), object_pairs_hook=OrderedDict)
    text = catalog["text"]

    unknown, incomplete, merged = [], [], 0
    for key, values in incoming.items():
        if key not in text:
            unknown.append(key); continue
        if not isinstance(values, dict):
            incomplete.append(f"{key}: not an object"); continue
        missing = [lang for lang in LANGUAGES if not str(values.get(lang, "")).strip()]
        if missing:
            incomplete.append(f"{key}: missing {', '.join(missing)}")
        entry = OrderedDict([("en", text[key]["en"])])
        for lang in LANGUAGES:
            value = str(values.get(lang, "")).strip() or text[key].get(lang)
            if value:
                entry[lang] = value
        text[key] = entry
        merged += 1
    uncovered = [key for key in text if key not in incoming]

    if not dry:
        catalog_path.write_text(json.dumps(catalog, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"{'checked' if dry else 'merged'} {merged} of {len(text)} keys into {catalog_path}")
    for title, rows in [("unknown keys (not in the catalogue)", unknown), ("incomplete keys", incomplete),
                        ("catalogue keys not in the file", uncovered)]:
        if rows:
            print(f"{title}: {len(rows)}")
            for row in rows[:50]:
                print(f"  {row}")
            if len(rows) > 50:
                print(f"  ... and {len(rows) - 50} more")
    still = {lang: sum(1 for v in text.values() if not v.get(lang)) for lang in LANGUAGES}
    print("texts still without: " + ", ".join(f"{lang} {n}" for lang, n in still.items()))
    sys.exit(1 if unknown or incomplete else 0)

if __name__ == "__main__":
    main()

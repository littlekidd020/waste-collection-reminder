#!/usr/bin/env python3
"""Writes every catalogue text key with its English to a flat JSON object, in catalogue order.

    python3 Tools/export_text.py [out.json]      (default: stdout)

The translator returns { "<key>": { "zh-Hans": ..., "mi": ..., "ko": ..., "hi": ... } } for merge_translations.py.
Keys prefixed "search." hold comma-separated search words; translate them as a list of words people would type.
"""
import json, sys
from collections import OrderedDict
from pathlib import Path

CATALOG = Path(__file__).resolve().parent.parent / "Sources" / "LensCore" / "Resources" / "catalog.json"

def main():
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"), object_pairs_hook=OrderedDict)
    flat = OrderedDict((key, values["en"]) for key, values in catalog["text"].items())
    out = json.dumps(flat, indent=1, ensure_ascii=False) + "\n"
    if len(sys.argv) > 1:
        Path(sys.argv[1]).write_text(out, encoding="utf-8")
        print(f"wrote {len(flat)} keys to {sys.argv[1]}", file=sys.stderr)
    else:
        sys.stdout.write(out)

if __name__ == "__main__":
    main()

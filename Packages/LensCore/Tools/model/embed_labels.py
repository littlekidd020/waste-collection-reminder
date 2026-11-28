"""Write one text embedding per catalogue thing, plus "nothing here" rows, for the app to match against.

usage:
  venv/bin/python -I scripts/embed_labels.py --model tinyclip-40m \
      --catalogue "<repo>/Packages/LensCore/Sources/LensCore/Resources" --out out/

--catalogue takes a JSON file or a folder (every *.json in it that has an "items" list is read).
Defaults to the stand-in at work/standin-catalogue.json.

Each thing's row is the L2-normalised mean of its English recognition prompts, each placed in every
template below (each prompt-template text embedding is normalised before averaging). Output:
  <out>/LensLabels.f32   little-endian Float32, rows x dim, row-major
  <out>/LensLabels.json  index: ids in row order, dim, model, logit scale, the "nothing here" rows
The app's score for a frame is softmax(logitScale * table . imageEmbedding) over all rows.
"""
import argparse
import hashlib
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np
import torch

from common import MODELS, WORK, load_clip

TEMPLATES = [
    "a photo of {}.",
    "a close-up photo of {}.",
    "{} on a kitchen bench.",
    "a hand holding {}.",
    "a photo of {} about to be thrown away.",
    "a blurry photo of {}.",
]
NOTHING = {
    "_nothing-bench": ["an empty kitchen bench", "a bare kitchen countertop with nothing on it"],
    "_nothing-floor": ["a photo of a floor", "a bare wooden floor", "a carpet"],
    "_nothing-wall": ["a plain wall", "a blank painted wall"],
    "_nothing-hand": ["an empty hand", "an open palm with nothing in it", "a person's hand"],
    "_nothing-blur": ["a blurry photo", "a dark blurry photo of nothing in particular"],
    "_nothing-room": ["a room interior", "a living room", "a kitchen"],
    "_nothing-person": ["a person's face", "a person", "a selfie", "people in a room"],
    "_nothing-pet": ["a dog", "a cat", "a pet animal"],
}
PROMPT_KEYS = ["prompts", "recognitionPrompts", "recognition_prompts", "visualPrompts"]


def _get(d, dotted):
    for k in dotted.split("."):
        if not isinstance(d, dict) or k not in d:
            return None
        d = d[k]
    return d


def read_catalogue(path):
    path = Path(path)
    files = sorted(path.glob("*.json")) if path.is_dir() else [path]
    items, texts = [], {}
    for f in files:
        data = json.loads(f.read_text())
        if isinstance(data, dict):
            t = data.get("text") or data.get("texts") or {}
            if isinstance(t, dict):
                texts.update(t)
            if isinstance(data.get("items"), list):
                items += data["items"]
    things = []
    for it in items:
        prompts = None
        for k in PROMPT_KEYS + ["recognition.prompts"]:
            v = _get(it, k)
            if isinstance(v, dict):  # {"en": [...]} form
                v = v.get("en")
            if v:
                prompts = list(v)
                break
        if not prompts:
            raise SystemExit(f"item {it.get('id')} has no English recognition prompts (looked for {PROMPT_KEYS})")
        things.append({"id": it["id"], "prompts": prompts})
    if not things:
        raise SystemExit(f"no items found in {path}")
    return things, files


@torch.no_grad()
def encode(clip, tok, sentences):
    batch = tok(sentences, padding=True, truncation=True, max_length=77, return_tensors="pt")
    e = clip.get_text_features(**batch)
    return e / e.norm(dim=-1, keepdim=True)


def row(clip, tok, sentences):
    m = encode(clip, tok, sentences).mean(0)
    return (m / m.norm()).numpy().astype("<f4")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="tinyclip-40m", choices=list(MODELS))
    ap.add_argument("--catalogue", default=str(WORK / "standin-catalogue.json"))
    ap.add_argument("--out", default=None)
    a = ap.parse_args()
    t0 = time.time()
    from transformers import CLIPTokenizerFast
    clip = load_clip(a.model)
    tok = CLIPTokenizerFast.from_pretrained(str(MODELS["clip-vit-b32"]["dir"]))  # same CLIP BPE vocab for both
    things, files = read_catalogue(a.catalogue)
    ids, rows = [], []
    for t in things:
        ids.append(t["id"])
        rows.append(row(clip, tok, [tpl.format(p) for p in t["prompts"] for tpl in TEMPLATES]))
    nothing_rows = []
    for nid, phrases in NOTHING.items():
        nothing_rows.append(len(ids))
        ids.append(nid)
        rows.append(row(clip, tok, phrases + [f"a photo of {p}." for p in phrases]))
    table = np.stack(rows).astype("<f4")
    out = Path(a.out) if a.out else WORK / a.model
    out.mkdir(parents=True, exist_ok=True)
    (out / "LensLabels.f32").write_bytes(table.tobytes())
    index = {
        "model": MODELS[a.model]["hf"],
        "modelKey": a.model,
        "dim": int(table.shape[1]),
        "rows": len(ids),
        "ids": ids,
        "nothingRows": nothing_rows,
        "logitScale": round(float(clip.logit_scale.exp()), 4),
        "templates": TEMPLATES,
        "catalogue": [str(f) for f in files],
        "promptsSHA256": hashlib.sha256("".join(t["id"] + "\t" + "\t".join(t["prompts"]) + "\n" for t in things).encode("utf-8")).hexdigest(),
        "catalogueSHA256": {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in files},
        "standIn": "standin-catalogue" in str(a.catalogue),
        "format": "little-endian Float32, rows x dim, row-major; rows are L2-normalised",
    }
    (out / "LensLabels.json").write_text(json.dumps(index, indent=1))
    print(f"{len(things)} things + {len(nothing_rows)} nothing rows, dim {table.shape[1]}, "
          f"logit scale {index['logitScale']}, {time.time() - t0:.1f}s -> {out}")


if __name__ == "__main__":
    main()

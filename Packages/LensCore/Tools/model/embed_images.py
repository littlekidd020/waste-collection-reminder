"""Embed every test photograph with the PyTorch original and every Core ML variant.

usage: venv/bin/python -I scripts/embed_images.py <model> [variant ...]
Writes work/<model>/emb-<variant>.npz (paths, emb) and prints the conversion check
(cosine similarity of each Core ML variant to the PyTorch fp32 embedding).
Images are centre-cropped to a square and resized to 224 exactly as the app does before
the model sees them; the model does everything else.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coremltools as ct
import numpy as np
import torch

from common import TESTSET, WORK, ImageEncoder, load_clip, mean_std, square_224, to_tensor

VARIANTS = ["fp32", "fp16", "int8-linear", "pal8", "pal6", "pal4"]


def image_paths():
    paths = sorted(p for p in (TESTSET / "commons").glob("*/*") if p.suffix.lower() in (".jpg", ".jpeg", ".png"))
    paths += sorted((TESTSET / "trashnet").glob("dataset-resized/*/*.jpg"))
    return [p for p in paths if "__MACOSX" not in str(p)]


def cached(model, variant, paths):
    f = WORK / model / f"emb-{variant}.npz"
    have = {}
    if f.exists():
        d = np.load(f)
        have = dict(zip(d["paths"].tolist(), d["emb"]))
    return f, have


def main(model, variants):
    paths = image_paths()
    rel = [str(p.relative_to(TESTSET)) for p in paths]
    print(model, len(paths), "photos")
    # PyTorch reference
    f, have = cached(model, "torch", rel)
    todo = [i for i, r in enumerate(rel) if r not in have]
    if todo:
        enc = ImageEncoder(load_clip(model), *mean_std(model)).eval()
        with torch.no_grad():
            for s in range(0, len(todo), 64):
                idx = todo[s:s + 64]
                x = torch.cat([to_tensor(square_224(paths[i])) for i in idx])
                for i, e in zip(idx, enc(x).numpy()):
                    have[rel[i]] = e
        np.savez(f, paths=np.array(rel), emb=np.stack([have[r] for r in rel]))
    ref = np.stack([have[r] for r in rel])
    for v in variants:
        f, hv = cached(model, v, rel)
        todo = [i for i, r in enumerate(rel) if r not in hv]
        if todo:
            m = ct.models.MLModel(str(WORK / model / f"{v}.mlpackage"), compute_units=ct.ComputeUnit.CPU_AND_NE)
            for i in todo:
                hv[rel[i]] = np.asarray(m.predict({"image": square_224(paths[i])})["embedding"]).reshape(-1)
            np.savez(f, paths=np.array(rel), emb=np.stack([hv[r] for r in rel]))
        e = np.stack([hv[r] for r in rel])
        cos = (e * ref).sum(1) / np.linalg.norm(e, axis=1) / np.linalg.norm(ref, axis=1)
        print(f"  {v:12s} vs torch: mean cos {cos.mean():.5f}  min {cos.min():.5f}  (n={len(cos)})  |e| mean {np.linalg.norm(e,axis=1).mean():.4f}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:] or VARIANTS)

"""Find why low-bit palettisation breaks: palettise only some op types and measure cosine on 120 photos.

usage: venv/bin/python -I scripts/probe_sensitivity.py <model>
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coremltools as ct
import coremltools.optimize as cto
import numpy as np

from common import TESTSET, WORK, square_224

model = sys.argv[1]
d = np.load(WORK / model / "emb-torch.npz")
paths, ref = d["paths"].tolist(), d["emb"]
idx = list(range(0, len(paths), len(paths) // 120))[:120]
imgs = [square_224(TESTSET / paths[i]) for i in idx]
base17 = ct.models.MLModel(str(WORK / model / "fp16.mlpackage"))
base18 = None


def cos(m, units=ct.ComputeUnit.CPU_AND_NE):
    m = ct.models.MLModel(m.get_spec(), weights_dir=m.weights_dir, compute_units=units)
    e = np.stack([np.asarray(m.predict({"image": im})["embedding"]).reshape(-1) for im in imgs])
    c = (e * ref[idx]).sum(1) / np.linalg.norm(e, axis=1) / np.linalg.norm(ref[idx], axis=1)
    return f"mean {c.mean():.4f} min {c.min():.4f}"


def pal(base, bits, gran="per_tensor", only=None, threshold=2048, **kw):
    op = cto.coreml.OpPalettizerConfig(nbits=bits, mode="kmeans", granularity=gran, weight_threshold=threshold, **kw)
    if only:
        cfg = cto.coreml.OptimizationConfig(global_config=None, op_type_configs={t: op for t in only})
    else:
        cfg = cto.coreml.OptimizationConfig(global_config=op)
    return cto.coreml.palettize_weights(base, cfg)


def ops(base):
    from collections import Counter
    prog = base._mil_program
    c = Counter()
    for f in prog.functions.values():
        for o in f.operations:
            if o.op_type == "const" and o.outputs[0].val is not None and np.asarray(o.outputs[0].val).size >= 2048:
                users = sorted({u.op_type for u in o.outputs[0].child_ops})
                c[(tuple(users), np.asarray(o.outputs[0].val).shape)] += 1
    return c


if __name__ == "__main__":
    print("fp16 ref", cos(base17))
    m4all = pal(base17, 4)
    print("pal4 all, CPU_ONLY", cos(m4all, ct.ComputeUnit.CPU_ONLY))
    for only in (["linear"], ["conv"], ["linear", "conv"]):
        print("pal4 only", only, cos(pal(base17, 4, only=only)))
    print("pal6 only linear+conv", cos(pal(base17, 6, only=["linear", "conv"])))

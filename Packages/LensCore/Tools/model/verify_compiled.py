"""Check the compiled ship model against the PyTorch original on 60 photos, and its I/O description."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import coremltools as ct, numpy as np
from common import OUT, TESTSET, WORK, square_224
model = sys.argv[1]
m = ct.models.CompiledMLModel(str(OUT / "LensImageEncoder.mlmodelc"), compute_units=ct.ComputeUnit.CPU_AND_NE)
d = np.load(WORK / model / "emb-torch.npz"); paths, ref = d["paths"].tolist(), d["emb"]
idx = list(range(0, len(paths), len(paths) // 60))[:60]
e = np.stack([np.asarray(m.predict({"image": square_224(TESTSET / paths[i])})["embedding"]).reshape(-1) for i in idx])
c = (e * ref[idx]).sum(1) / np.linalg.norm(e, axis=1) / np.linalg.norm(ref[idx], axis=1)
print(f"compiled vs torch: mean {c.mean():.5f} min {c.min():.5f} n={len(c)}; |e| {np.linalg.norm(e,axis=1).min():.4f}-{np.linalg.norm(e,axis=1).max():.4f}")
spec = ct.models.MLModel(str(OUT / "build" / "LensImageEncoder.mlpackage")).get_spec()
print(spec.description.input, spec.description.output, "spec version", spec.specificationVersion)

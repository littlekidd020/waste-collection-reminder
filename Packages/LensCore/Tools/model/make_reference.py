import sys, json, numpy as np
sys.path.insert(0, sys.argv[1])
from common import square_224, to_tensor, load_clip, mean_std, ImageEncoder
import coremltools as ct, torch
src, outdir, mlmodelc = sys.argv[2], sys.argv[3], sys.argv[4]
im = square_224(src)
im.save(f"{outdir}/LensReference.png")
from PIL import Image
im = Image.open(f"{outdir}/LensReference.png").convert("RGB")
m = ct.models.CompiledMLModel(mlmodelc, compute_units=ct.ComputeUnit.CPU_ONLY)
e = np.array(m.predict({"image": im})["embedding"], dtype=np.float32).reshape(-1)
e = e / np.linalg.norm(e)
clip = load_clip("tinyclip-40m"); mean, std = mean_std("tinyclip-40m")
with torch.no_grad():
    t = ImageEncoder(clip, mean, std)(to_tensor(im)).numpy().reshape(-1)
print("coreml cpu vs torch fp32 cosine", float(e @ t))
e.astype("<f4").tofile(f"{outdir}/LensReference.f32")

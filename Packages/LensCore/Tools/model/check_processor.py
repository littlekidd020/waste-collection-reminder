"""Independent check of preprocessing: Hugging Face's own CLIPProcessor + get_image_features on the
original photo, against the Core ML fp32 embedding of the app-style 224 square."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np, torch
from PIL import Image
from transformers import CLIPImageProcessor
from common import MODELS, TESTSET, WORK, load_clip
model = sys.argv[1]
proc = CLIPImageProcessor.from_pretrained(str(MODELS[model]["dir"]))
clip = load_clip(model)
d = np.load(WORK / model / "emb-fp32.npz")
paths, emb = d["paths"].tolist(), d["emb"]
idx = list(range(0, len(paths), max(1, len(paths) // 120)))
cs = []
with torch.no_grad():
    for i in idx:
        px = proc(images=Image.open(TESTSET / paths[i]).convert("RGB"), return_tensors="pt")["pixel_values"]
        e = clip.get_image_features(pixel_values=px)[0].numpy()
        cs.append(float(e @ emb[i] / np.linalg.norm(e) / np.linalg.norm(emb[i])))
cs = np.array(cs)
print(f"{model}: Core ML fp32 vs HF CLIPProcessor pipeline: mean {cs.mean():.5f} min {cs.min():.5f} n={len(cs)}")

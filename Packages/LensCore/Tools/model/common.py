"""Shared helpers: model loading, preprocessing that matches the app, and the wrapped image encoder."""
import json
import os
from pathlib import Path

import numpy as np
import torch
from PIL import Image

# The working folder with weights/, work/ and out/. Set LENS_ML when running these scripts from the package copy.
ML = Path(os.environ.get("LENS_ML", Path(__file__).resolve().parent.parent))
WEIGHTS = ML / "weights"
WORK = ML / "work"
OUT = ML / "out"
LENS = ML.parent
TESTSET = LENS / "testset"

MODELS = {
    "tinyclip-40m": {"dir": WEIGHTS / "tinyclip-40m", "hf": "wkcn/TinyCLIP-ViT-40M-32-Text-19M-LAION400M"},
    "clip-vit-b32": {"dir": WEIGHTS / "clip-vit-b32", "hf": "openai/clip-vit-base-patch32"},
}
SIZE = 224


def load_clip(name):
    from transformers import CLIPModel
    m = CLIPModel.from_pretrained(str(MODELS[name]["dir"]), torch_dtype=torch.float32)
    m.eval()
    return m


def mean_std(name):
    cfg = json.loads((MODELS[name]["dir"] / "preprocessor_config.json").read_text())
    return cfg["image_mean"], cfg["image_std"]


class ImageEncoder(torch.nn.Module):
    """RGB in 0...1 (Core ML scales 0...255 by 1/255), 224x224. Normalises with the model's own
    mean and std, runs the vision tower and projection, and L2-normalises the embedding."""

    def __init__(self, clip, mean, std):
        super().__init__()
        self.vision = clip.vision_model
        self.proj = clip.visual_projection
        self.register_buffer("mean", torch.tensor(mean).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor(std).view(1, 3, 1, 1))

    def forward(self, x):
        x = (x - self.mean) / self.std
        pooled = self.vision(pixel_values=x).pooler_output
        e = self.proj(pooled)
        return e / torch.sqrt((e * e).sum(dim=-1, keepdim=True) + 1e-12)


def square_224(path):
    """What the app does: centre square crop, then resize to 224 (bicubic). Returns a PIL RGB image."""
    im = Image.open(path).convert("RGB")
    w, h = im.size
    s = min(w, h)
    im = im.crop(((w - s) // 2, (h - s) // 2, (w - s) // 2 + s, (h - s) // 2 + s))
    return im.resize((SIZE, SIZE), Image.BICUBIC)


def to_tensor(im):
    a = np.asarray(im, dtype=np.float32) / 255.0
    return torch.from_numpy(a).permute(2, 0, 1).unsqueeze(0)

"""Convert each candidate's image encoder to Core ML programs (iOS 17) and make compressed variants.

usage: venv/bin/python -I scripts/convert.py [model ...]
Writes work/<model>/<variant>.mlpackage
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coremltools as ct
import coremltools.optimize as cto
import torch

from common import MODELS, SIZE, WORK, ImageEncoder, load_clip, mean_std


def convert(name):
    clip = load_clip(name)
    enc = ImageEncoder(clip, *mean_std(name)).eval()
    x = torch.rand(1, 3, SIZE, SIZE)
    with torch.no_grad():
        ref = clip.get_image_features(pixel_values=(x - enc.mean) / enc.std)
        ref = ref / ref.norm(dim=-1, keepdim=True)
        assert torch.allclose(ref, enc(x), atol=1e-5), "wrapper differs from get_image_features"
        traced = torch.jit.trace(enc, x)
    out = WORK / name
    out.mkdir(parents=True, exist_ok=True)
    inputs = [ct.ImageType(name="image", shape=(1, 3, SIZE, SIZE), scale=1 / 255.0, bias=[0, 0, 0],
                           color_layout=ct.colorlayout.RGB)]
    outputs = [ct.TensorType(name="embedding")]
    models = {}
    for variant, precision in [("fp32", ct.precision.FLOAT32), ("fp16", ct.precision.FLOAT16)]:
        m = ct.convert(traced, inputs=inputs, outputs=outputs, convert_to="mlprogram",
                       minimum_deployment_target=ct.target.iOS17, compute_precision=precision)
        m.short_description = f"{MODELS[name]['hf']} image encoder, L2-normalised {variant}"
        m.author = "Converted for Bin Day NZ from " + MODELS[name]["hf"] + " (MIT)"
        m.license = "MIT"
        m.save(str(out / f"{variant}.mlpackage"))
        models[variant] = m
    base = models["fp16"]
    variants = {
        "int8-linear": lambda: cto.coreml.linear_quantize_weights(base, cto.coreml.OptimizationConfig(
            global_config=cto.coreml.OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8",
                                                             granularity="per_channel"))),
        "pal8": lambda: cto.coreml.palettize_weights(base, cto.coreml.OptimizationConfig(
            global_config=cto.coreml.OpPalettizerConfig(nbits=8, mode="kmeans", granularity="per_tensor"))),
        "pal6": lambda: cto.coreml.palettize_weights(base, cto.coreml.OptimizationConfig(
            global_config=cto.coreml.OpPalettizerConfig(nbits=6, mode="kmeans", granularity="per_tensor"))),
        "pal4": lambda: cto.coreml.palettize_weights(base, cto.coreml.OptimizationConfig(
            global_config=cto.coreml.OpPalettizerConfig(nbits=4, mode="kmeans", granularity="per_tensor"))),
    }
    for v, make in variants.items():
        m = make()
        m.save(str(out / f"{v}.mlpackage"))
        print(name, v, "saved", flush=True)


if __name__ == "__main__":
    for n in sys.argv[1:] or list(MODELS):
        convert(n)

"""Extra variants that need the iOS 18 opset: per-grouped-channel palettisation (4 and 6 bit,
group size 16). The brief's target is iOS 17; the app's floor is iOS 26, so these would run on every
supported phone, but they are an addition to the brief, labelled "-g16-ios18".

usage: venv/bin/python -I scripts/convert_ios18.py [model ...]
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coremltools as ct
import coremltools.optimize as cto
import torch

from common import MODELS, SIZE, WORK, ImageEncoder, load_clip, mean_std


def main(name):
    clip = load_clip(name)
    enc = ImageEncoder(clip, *mean_std(name)).eval()
    with torch.no_grad():
        traced = torch.jit.trace(enc, torch.rand(1, 3, SIZE, SIZE))
    base = ct.convert(traced, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS18,
                      compute_precision=ct.precision.FLOAT16,
                      inputs=[ct.ImageType(name="image", shape=(1, 3, SIZE, SIZE), scale=1 / 255.0,
                                           bias=[0, 0, 0], color_layout=ct.colorlayout.RGB)],
                      outputs=[ct.TensorType(name="embedding")])
    for bits in (4, 6):
        cfg = cto.coreml.OptimizationConfig(global_config=cto.coreml.OpPalettizerConfig(
            nbits=bits, mode="kmeans", granularity="per_grouped_channel", group_size=16))
        m = cto.coreml.palettize_weights(base, cfg)
        m.license = "MIT"
        m.save(str(WORK / name / f"pal{bits}-g16-ios18.mlpackage"))
        print(name, bits, "saved", flush=True)


if __name__ == "__main__":
    for n in sys.argv[1:] or list(MODELS):
        main(n)

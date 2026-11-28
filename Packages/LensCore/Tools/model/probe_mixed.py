"""Mixed-precision palettisation trials (iOS 18 base): patch-embedding conv at 8 bit, linear layers at 4 or 6 bit grouped.

usage: venv/bin/python -I scripts/probe_mixed.py <model>
"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import coremltools as ct, coremltools.optimize as cto, torch
from common import SIZE, WORK, ImageEncoder, load_clip, mean_std
import probe_sensitivity as ps

model = sys.argv[1]
clip = load_clip(model)
enc = ImageEncoder(clip, *mean_std(model)).eval()
with torch.no_grad():
    traced = torch.jit.trace(enc, torch.rand(1, 3, SIZE, SIZE))
base = ct.convert(traced, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS18, compute_precision=ct.precision.FLOAT16,
                  inputs=[ct.ImageType(name="image", shape=(1, 3, SIZE, SIZE), scale=1 / 255.0, bias=[0, 0, 0], color_layout=ct.colorlayout.RGB)],
                  outputs=[ct.TensorType(name="embedding")])
P = cto.coreml.OpPalettizerConfig
for name, lin in [("lin4g16", P(nbits=4, mode="kmeans", granularity="per_grouped_channel", group_size=16)),
                  ("lin4g4", P(nbits=4, mode="kmeans", granularity="per_grouped_channel", group_size=4)),
                  ("lin6g16", P(nbits=6, mode="kmeans", granularity="per_grouped_channel", group_size=16))]:
    cfg = cto.coreml.OptimizationConfig(global_config=None, op_type_configs={"linear": lin, "conv": P(nbits=8, mode="kmeans", granularity="per_tensor")})
    m = cto.coreml.palettize_weights(base, cfg)
    out = WORK / model / f"mix-conv8-{name}-ios18.mlpackage"
    m.save(str(out))
    mb = sum(f.stat().st_size for f in out.rglob("*") if f.is_file()) / 1e6
    print(model, name, f"{mb:.1f} MB", ps.cos(m), flush=True)

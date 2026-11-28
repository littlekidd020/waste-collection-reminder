"""Latency of one prediction on this Mac, through coremltools' predict (includes Python overhead).

usage: venv/bin/python -I scripts/latency.py <path.mlpackage or .mlmodelc> [UNITS ...]
"""
import sys
import time

import coremltools as ct
import numpy as np
from PIL import Image

path = sys.argv[1]
units = sys.argv[2:] or ["CPU_AND_NE", "CPU_ONLY", "ALL"]
img = Image.fromarray(np.random.default_rng(0).integers(0, 255, (224, 224, 3), dtype=np.uint8))
for u in units:
    t0 = time.perf_counter()
    if path.endswith(".mlmodelc"):
        m = ct.models.CompiledMLModel(path, compute_units=getattr(ct.ComputeUnit, u))
    else:
        m = ct.models.MLModel(path, compute_units=getattr(ct.ComputeUnit, u))
    load = time.perf_counter() - t0
    for _ in range(5):
        m.predict({"image": img})
    ts = []
    for _ in range(50):
        t = time.perf_counter(); m.predict({"image": img}); ts.append((time.perf_counter() - t) * 1000)
    print(f"{u:11s} load {load:.2f}s  median {np.median(ts):.2f} ms  p90 {np.percentile(ts, 90):.2f} ms")

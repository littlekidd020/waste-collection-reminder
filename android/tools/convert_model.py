#!/usr/bin/env python3
"""Turn LensCore's Core ML image encoder and label table into the files Sort reads on Android.

Reads the compiled model's program (model.mil) and weights (weight.bin): 8-bit indices into a 256-entry fp16
palette per tensor. Writes src/main/assets/lens/encoder.bin, which holds each matrix as int8 with one scale per
output row, so the app can multiply with integer dot products. Needs only the Python standard library.
Run from android/ after the iOS model or its label table changes. LensEncoderTest checks the result.
"""
import pathlib
import re
import shutil
import struct
from array import array

ROOT = pathlib.Path(__file__).resolve().parents[2]
MODEL = ROOT / "Packages/LensCore/Sources/LensCore/Model"
OUT = ROOT / "android/app/src/main/assets/lens"
LAYERS, WIDTH, HIDDEN, TOKENS, PATCH = 12, 512, 2048, 50, 3 * 32 * 32

mil = (MODEL / "LensImageEncoder.mlmodelc/model.mil").read_text()
blob = (MODEL / "LensImageEncoder.mlmodelc/weights/weight.bin").read_bytes()
tensors = {}
for line in mil.splitlines():
    if "BLOBFILE" in line:
        name = re.search(r"> (\w+) = ", line).group(1)
        tensors[name] = [int(n) for n in re.findall(r"uint64, \[\]>\((\d+)\)", line)]


def data(offset):
    """The bytes behind a blob's 64-byte metadata record."""
    sentinel, _, size, start = struct.unpack_from("<IIQQ", blob, offset)
    assert sentinel == 0xDEADBEEF, f"no blob record at {offset}"
    return blob[start:start + size]


def halves(raw):
    return struct.unpack(f"<{len(raw) // 2}e", raw)


def floats(name, count):
    """A vector, palettised or plain fp16."""
    if name + "_palettized" in tensors:
        indices, lut = (data(o) for o in tensors[name + "_palettized"])
        palette = halves(lut)
        values = [palette[i] for i in indices]
    else:
        values = halves(data(tensors[name][0]))
    assert len(values) == count, f"{name}: {len(values)} values, expected {count}"
    return struct.pack(f"<{count}f", *values)


def matrix(name, rows, cols):
    """One float scale per output row, then the rows as int8."""
    indices, lut = (data(o) for o in tensors[name + "_palettized"])
    palette = halves(lut)
    assert len(indices) == rows * cols, f"{name}: {len(indices)} values, expected {rows * cols}"
    scales, body = array("f"), bytearray()
    for r in range(rows):
        row = indices[r * cols:(r + 1) * cols]
        scale = max(abs(palette[i]) for i in set(row)) / 127 or 1.0
        scales.append(scale)
        body += row.translate(bytes(round(max(-127, min(127, v / scale))) & 0xFF for v in palette))
    return struct.pack(f"<{rows}f", *scales) + body


def linear(name, rows, cols):
    return matrix(f"{name}_weight_to_fp16", rows, cols) + floats(f"{name}_bias_to_fp16", rows)


def norm(name):
    return floats(f"{name}_weight_to_fp16", WIDTH) + floats(f"{name}_bias_to_fp16", WIDTH)


OUT.mkdir(parents=True, exist_ok=True)
with open(OUT / "encoder.bin", "wb") as f:
    f.write(b"LENS0001")
    f.write(matrix("vision_embeddings_patch_embedding_weight_to_fp16", WIDTH, PATCH))
    f.write(floats("expand_dims_0_to_fp16", WIDTH))
    f.write(floats("op_48_to_fp16", TOKENS * WIDTH))
    f.write(norm("vision_pre_layrnorm"))
    for i in range(LAYERS):
        layer = f"vision_encoder_layers_{i}_"
        f.write(norm(layer + "layer_norm1"))
        for part in ("q", "k", "v", "out"):
            f.write(linear(f"{layer}self_attn_{part}_proj", WIDTH, WIDTH))
        f.write(norm(layer + "layer_norm2"))
        f.write(linear(layer + "mlp_fc1", HIDDEN, WIDTH))
        f.write(linear(layer + "mlp_fc2", WIDTH, HIDDEN))
    f.write(norm("vision_post_layernorm"))
    f.write(matrix("proj_weight_to_fp16", WIDTH, WIDTH))
for name in ("LensLabels.f32", "LensLabels.json", "LICENSE-TinyCLIP.txt", "LICENSE-OpenAI-CLIP.txt"):
    shutil.copyfile(MODEL / name, OUT / name)
tests = ROOT / "android/app/src/test/resources"
tests.mkdir(parents=True, exist_ok=True)
for name in ("LensReference.png", "LensReference.f32"):
    shutil.copyfile(MODEL / name, tests / name)
print(f"encoder.bin {(OUT / 'encoder.bin').stat().st_size / 1e6:.1f} MB")

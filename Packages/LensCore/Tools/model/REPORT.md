# Sort recognition model: report (14 to 15 Nov 2026)

## Recommendation
**TinyCLIP ViT-40M/32 (LAION-400M), image encoder only, 8-bit palettised (k-means, per tensor), Core ML program, iOS 17 target.**
- Compiled size 38 MB (`LensImageEncoder.mlmodelc`; the .mlpackage is 40.0 MB). Label table 232 KB.
- Licence: MIT (Microsoft, TinyCLIP); TinyCLIP inherits weights from OpenAI CLIP (MIT). Ship both licence texts.
- On 199 in-catalogue Commons photographs (53 labels): top-1 74.9 %, top-3 87.4 %, bin right 86.4 %.
- With the confidence rule below it answers 41 % of photos; 96 % of those answers are right and 97.5 % have the right bin.

OpenAI CLIP ViT-B/32 is no better at a size that fits. At fp16 or 8-bit it scores about the same on things (73.9 to 74.9 % top-1) and better on TrashNet, but 8-bit is 88 MB. Its only variants near 45 MB (4-bit linear layers with an 8-bit patch embedding, iOS 18 opset, 45.7 to 46.2 MB) drift to 0.92 to 0.94 cosine from the original and lose 3 to 6 points on TrashNet. TinyCLIP 8-bit keeps 0.9965 cosine.

## Files in out/
| File | What |
|---|---|
| `LensImageEncoder.mlmodelc/` | compiled model (`xcrun coremlcompiler compile`, Xcode 26.3, compiler 3500.32.1) |
| `build/LensImageEncoder.mlpackage` | the package it was compiled from |
| `LensLabels.f32` | 116 rows x 512, little-endian Float32, L2-normalised |
| `LensLabels.json` | row ids in order, dim, model, `logitScale` 50.0043, `nothingRows` [110..115], templates, catalogue SHA-256 |
| `LICENSE-TinyCLIP.txt`, `LICENSE-OpenAI-CLIP.txt` | licence texts to ship |
| `SHA256SUMS-out.txt`, `SHA256SUMS-downloads.txt` | hashes |

### How the app uses it
- Input `image`: a 224 x 224 RGB picture (the centre square of the ring view, resized to 224). The app supplies nothing else. Inside, the model scales 0..255 to 0..1, subtracts the CLIP mean (0.48145466, 0.4578275, 0.40821073), divides by the std (0.26862954, 0.26130258, 0.27577711), runs the encoder and projection, and L2-normalises.
- Output `embedding`: [1, 512] Float16, unit length.
- Score: `p = softmax(50.0043 * table . embedding)` over all 116 rows, including the six "nothing here" rows.
- Set `MLModelConfiguration.computeUnits = .cpuAndNeuralEngine` (see the GPU crash under "What I could not verify").
- The table was built from the real catalogue (`catalog.json` version 1, reviewed 2026-11-15, 110 things, 231 English prompts, SHA-256 b22c0306e611685616b1f52e54c95a63378f03280c50cc426ff0d321ec1f3e0d). Re-run `embed_labels.py` whenever the catalogue changes (about 10 s).

## Confidence rule
**Answer only when p(top) >= 0.70.** That already means a margin of at least 0.40 over the runner-up, and a separate margin test changed nothing at this threshold. Below it, show "Not sure" with the top three.

| Rule (pal8) | answered, in-catalogue | right | bin right | out-of-catalogue photos answered |
|---|---|---|---|---|
| p >= 0.60 (highest coverage with >= 95 %) | 97 / 199 (48.7 %) | 95.9 % | 95.9 % | 9 / 29 |
| **p >= 0.70 (recommended)** | **81 / 199 (40.7 %)** | **96.3 %** (Wilson 95 % CI 89.7 to 98.7) | **97.5 %** | 9 / 29 |
| p >= 0.80 | 61 / 199 (30.7 %) | 98.4 % | 98.4 % | 8 / 29 |

Honesty notes:
- The threshold was chosen on the same photographs it is reported on. As a split check, I tuned on the even-numbered photos of each label and tested on the odd ones, then the reverse. Held-out precision ranged from 83 % to 100 %: the set is too small to pin a threshold. 0.70 is one step above the grid best, on a flat stretch (0.6 to 0.8 all give 96 to 98 %).
- **Things outside the catalogue get confident wrong answers.** Of the 29 photos of things not in the catalogue, 9 pass the rule: plain toothbrushes read as "electric toothbrush" (p 0.98 to 0.99) and metal cutlery as "disposable cutlery" (p 0.95 to 0.98). No threshold fixes this. The catalogue needs a manual toothbrush and metal cutlery, or sharper prompts for those two. If these count as wrong, precision under the rule is 87 %.
- These are single photos, not a steadied multi-frame reading. The app's frame aggregator should only help.
- On TrashNet (studio photos, material classes) the same rule answers 16 % of photos, with 74 % bin right. Its bin truth is coarse (all plastic counted as recycling), so treat it as a stress test only.

## Size and accuracy
Commons: 199 in-catalogue photos (53 labels). 29 more photos of 7 labels with no catalogue thing are kept apart. TrashNet: 2,527 photos in 6 material classes, scored on material and bin. Cosine is the mean (min) similarity of the Core ML embedding to the PyTorch fp32 embedding over 2,755 photos, run on CPU + Neural Engine. All accuracy figures are percentages.

| Model : variant | Target | MB | Cosine mean (min) | Top-1 | Top-3 | Bin | TrashNet material | TrashNet bin |
|---|---|---|---|---|---|---|---|---|
| TinyCLIP : PyTorch fp32 | | | 1 | 74.9 | 87.9 | 85.9 | 64.5 | 56.0 |
| TinyCLIP : fp32 | iOS 17 | 158.9 | 1.00000 (1.00000) | 74.9 | 87.9 | 85.9 | 64.5 | 56.0 |
| TinyCLIP : fp16 | iOS 17 | 79.5 | 0.99961 (0.99347) | 75.9 | 87.9 | 85.9 | 64.2 | 55.8 |
| TinyCLIP : int8 linear | iOS 17 | 40.1 | 0.99811 (0.97978) | 75.4 | 87.9 | 86.4 | 64.6 | 56.4 |
| **TinyCLIP : pal8** | iOS 17 | **40.0** | **0.99651 (0.95749)** | **74.9** | **87.4** | **86.4** | **64.8** | **56.2** |
| TinyCLIP : pal6 | iOS 17 | 30.0 | 0.96182 (0.83494) | 72.4 | 85.4 | 83.4 | 61.9 | 53.2 |
| TinyCLIP : pal4 | iOS 17 | 20.1 | 0.29294 (0.09627) | 2.5 | 4.5 | 16.1 | 12.2 | 1.5 |
| TinyCLIP : pal6 grouped g16 | iOS 18 | 30.5 | 0.97889 (0.85507) | 70.9 | 84.9 | 84.9 | 63.5 | 54.2 |
| TinyCLIP : pal4 grouped g16 | iOS 18 | 20.3 | 0.50181 (0.22725) | 23.1 | 34.7 | 36.7 | 21.8 | 26.5 |
| TinyCLIP : conv 8 + linear 6 g16 | iOS 18 | 30.9 | 0.99105 (0.93738) | 72.9 | 85.9 | 85.4 | 63.9 | 54.6 |
| TinyCLIP : conv 8 + linear 4 g4 | iOS 18 | 21.4 | 0.89556 (0.64956) | 69.8 | 83.4 | 82.4 | 56.7 | 48.6 |
| CLIP B/32 : PyTorch fp32 | | | 1 | 73.9 | 90.5 | 83.4 | 70.8 | 67.2 |
| CLIP B/32 : fp16 | iOS 17 | 175.8 | 0.99954 (0.99768) | 73.9 | 90.5 | 82.4 | 70.7 | 66.8 |
| CLIP B/32 : int8 linear | iOS 17 | 88.3 | 0.99570 (0.89953) | 74.4 | 91.0 | 82.4 | 70.9 | 67.3 |
| CLIP B/32 : pal8 | iOS 17 | 88.2 | 0.99612 (0.96423) | 74.9 | 91.5 | 83.9 | 70.2 | 66.6 |
| CLIP B/32 : pal6 | iOS 17 | 66.2 | 0.96834 (0.84678) | 76.9 | 88.9 | 83.9 | 69.2 | 65.9 |
| CLIP B/32 : pal4 | iOS 17 | 44.3 | 0.51895 (0.13093) | 10.1 | 17.6 | 35.7 | 23.6 | 38.1 |
| CLIP B/32 : conv 8 + linear 6 g16 | iOS 18 | 67.5 | 0.99400 (0.95684) | 73.4 | 91.0 | 82.9 | 69.7 | 66.9 |
| CLIP B/32 : conv 8 + linear 4 g16 | iOS 18 | 45.7 | 0.91879 (0.79622) | 76.4 | 89.9 | 85.9 | 64.4 | 59.9 |
| CLIP B/32 : conv 8 + linear 4 g4 | iOS 18 | 46.2 | 0.94014 (0.83494) | 73.9 | 91.5 | 83.4 | 67.4 | 65.8 |

One photo is 0.5 points of top-1, so differences of a point or two are noise. The iOS 18 rows are additions to the brief: the app's floor is iOS 26, so they would run on every supported phone.

Why 4-bit fails: palettising only the patch-embedding convolution to 4 bits drops cosine to 0.30 (`probe_sensitivity.py`). Keeping that convolution at 8 bits and the linear layers at 4 bits still leaves 0.86 to 0.94. A good 4-bit model would need quantisation-aware training or data-calibrated compression. I did not attempt either.

### Per thing, chosen model (Commons, 1 to 7 photos per label)
- Perfect top-1: AA batteries, button cell battery, bread, ceramic mug, charging cable, chip packet, drinking glass, fallen leaves, glass jar, light bulb, mobile phone, paint tin, pair of shoes, paper towel roll, pizza box, plastic drink bottle, plastic milk bottle, polystyrene foam packaging, t-shirt, till receipt, chicken bones, apple core, grass clippings, milk or juice carton.
- Weak (top-1 / bin):
  - glass bottle 17 % / 17 %: 4 of 6 named "soft-drink bottle". Glass versus plastic is the main bin risk.
  - spray bottle 60 % / 20 %
  - ice cream tub 20 % / 80 %
  - yoghurt pot 0 % / 50 % (2 photos)
  - ceramic plate 0 % / 0 % (2 photos, read as "disposable plate")
  - cling film 0 % / 100 %
  - gas canister 40 % / 60 %
  - plastic bag 40 % / 100 %
  - bubble wrap 50 % / 100 %
  - cardboard box 50 % / 100 %
  - steel food tin 50 % / 100 % (read as "margarine tub")
  - drink can 60 % / 60 %
  - shampoo bottle 60 % / 60 %
- Full tables are in `../work/eval.json` (`perThing`, `confusions`, `perTrashnet`).

How "bin right" works (`scripts/evaluate.py`): a guess with one possible bin is right when the truth has exactly that bin. When the guess's verdict needs a yes-or-no question, it is right when every bin the truth can have is reachable from it.

## Conversion check
- The wrapper (`scripts/common.py`, `ImageEncoder`) matches Hugging Face `get_image_features` plus L2 normalisation to 1e-5 on random input (asserted during conversion).
- Core ML fp32 against PyTorch fp32 on 2,755 real photographs (228 Commons, 2,527 TrashNet), same 224 square input: mean 1.00000, min 1.00000 for both models. fp16 on CPU + Neural Engine: mean 0.9996 (TinyCLIP), 0.9995 (B/32).
- Independent preprocessing check, Core ML fp32 against Hugging Face's own `CLIPImageProcessor` pipeline run on the original photo, 124 photos: mean 0.9985 (min 0.981) for TinyCLIP, 0.9990 (min 0.990) for B/32. The small gap comes from crop-then-resize versus resize-then-crop.
- The compiled `.mlmodelc` in `out/` against PyTorch on 60 photos: mean 0.99649, min 0.99153.

## Latency on this Mac (Apple silicon, macOS 26.5.1)
Compiled pal8 model, called through coremltools `predict` (includes Python overhead), 50 runs after 5 warm-ups:
- CPU + Neural Engine: median 4.2 ms (p90 4.5 ms)
- all units: 7.7 ms
- CPU only: 5.0 ms

First load on the Neural Engine took 4.4 s.

## Environment
- macOS 26.5.1, Xcode 26.3 (17C529).
- Python 3.11.15, the uv-managed interpreter already on the Mac. coremltools 9.0 wheels stop at Python 3.13, so the system 3.14 was not usable.
- coremltools 9.0, the latest on PyPI. Its release notes say "Support for PyTorch 2.7", and it warns that 2.7.0 is the newest version tested, so torch is pinned to 2.7.0.
- Other packages: transformers 4.57.6, numpy 2.2.6, scikit-learn 1.5.1 (coremltools' stated maximum), safetensors 0.8.0, huggingface_hub 0.36.2, pillow 13.0.0, protobuf 7.36.2.
- PyPI downloads cached in `uvcache/`: 965 MB.
- Compression APIs were checked against the current coremltools guide: `OpPalettizerConfig` (`nbits`, `mode`, `granularity`, `group_size`), `OpLinearQuantizerConfig` and `linear_quantize_weights`. `per_grouped_channel` needs iOS 18.

## Downloads (each from the publisher's own repository, at a pinned commit)
| File | URL | Bytes | SHA-256 |
|---|---|---|---|
| TinyCLIP `model.safetensors` | https://huggingface.co/wkcn/TinyCLIP-ViT-40M-32-Text-19M-LAION400M/resolve/95ec8197b3f2fe7f747865c61ca556cf0768b2f7/model.safetensors | 336,859,508 | 1b08131ac0ac54429aab216c397c550527d31f5682afb5d21d35091ad39538ae |
| TinyCLIP config.json, preprocessor_config.json, tokenizer.json, README.md | same repo and commit | 4,602 / 316 / 2,224,041 / 5,996 | `SHA256SUMS-downloads.txt` |
| CLIP B/32 `pytorch_model.bin` | https://huggingface.co/openai/clip-vit-base-patch32/resolve/3d74acf9a28c67741b2f4f2ea7635f0aaf6f0268/pytorch_model.bin | 605,247,071 | a63082132ba4f97a80bea76823f544493bffa8082296d62d71581a4feff1576f |
| CLIP B/32 config, preprocessor and tokenizer files, README | same repo and commit | small | `SHA256SUMS-downloads.txt` |
| TinyCLIP licence | https://raw.githubusercontent.com/wkcn/TinyCLIP/main/LICENSE (byte-identical to https://raw.githubusercontent.com/microsoft/Cream/main/TinyCLIP/LICENSE, which the model card links) | 1,769 | 583acc0d9c74def18ec24e56964421bf1fac1fa2d60451e75e6681d5ae58a3f6 |
| OpenAI CLIP licence | https://raw.githubusercontent.com/openai/CLIP/main/LICENSE | 1,064 | 987e63b32f6c89ff5160e429458a872ff048e6860b590a3912e938f9da8f14db |

The weight hashes match the LFS object ids from the Hugging Face tree API. The repository authors are `wkcn` (Kan Wu, TinyCLIP's author; the card points to Microsoft's Cream repository) and `openai`.

### Licences
- **TinyCLIP**: the HF card says `license: mit`. The LICENSE file is MIT, Copyright (c) Microsoft Corporation, and lists CLIP and OpenCLIP as MIT components. MIT allows use and distribution in a free App Store app as long as the notice is included. Ship both licence files in the app's acknowledgements: TinyCLIP's weights are inherited from CLIP, so the OpenAI notice goes too.
- **OpenAI CLIP**: MIT, Copyright (c) 2021 OpenAI. The model card adds that any deployed use case is "currently out of scope". That is an intended-use statement, not a licence term, and TinyCLIP (built from CLIP, trained on LAION-400M) inherits the same caution. This is not legal advice; the owner should be told.
- Neither repository has a separate weights licence, so I read the MIT grant as covering the weights as published.

## What I could not verify
- Nothing was run on an iPhone: no device latency, no A14 Neural Engine behaviour, no Simulator run.
- The `int8-linear` variants crash Core ML's GPU path on this Mac (`MPSGraph ... MLIR pass manager failed`) under `.all` and `.cpuAndGPU`. pal8 runs on every compute unit. I could not check whether the iPhone GPU path has the same crash; it is one more reason to pick pal8.
- The six "nothing here" rows are untested: the test set has no photos of an empty bench, floor or wall.
- The test photos come from Commons: well lit, deliberate, often studio-like, with many overseas brands. They are much cleaner than a phone held over a bin in a dim kitchen, so expect lower accuracy and coverage in real use. With 1 to 7 photos per label, per-thing figures are noisy. When I measured, the test-set README still said 59 of 60 labels were vetted; 228 Commons photos were present, including 3 compact discs.
- TrashNet's bin truth is a coarse per-class mapping.
- Neither the model nor the prompts were tuned on these photos. Only the confidence threshold was chosen on them (see Confidence rule).

## Rebuild from scratch, in order
`zsh scripts/build_all.sh` runs every step. By hand, from `<scratch>/lens/ml` with `UV_CACHE_DIR=$PWD/uvcache HF_HOME=$PWD/hf`:
1. `uv venv venv --python <uv cpython 3.11>`, then `uv pip install` the pinned versions above.
2. Download the weights at the pinned commits (the curl lines are in `build_all.sh`), then run `shasum -a 256 -c out/SHA256SUMS-downloads.txt`.
3. `venv/bin/python -I scripts/convert.py`: fp32, fp16, int8, pal8, pal6 and pal4 for both models, iOS 17.
4. Optional extras: `scripts/convert_ios18.py`, `scripts/probe_mixed.py <model>`.
5. `scripts/embed_images.py <model> <variants...>` for the embeddings and the cosine check, then `scripts/check_processor.py <model>`.
6. `scripts/embed_labels.py --model tinyclip-40m --catalogue "<repo>/Packages/LensCore/Sources/LensCore/Resources"`.
7. `scripts/evaluate.py --catalogue <catalog.json> --chosen tinyclip-40m:pal8`.
8. `zsh scripts/package.sh tinyclip-40m pal8`: copies the files, compiles with `xcrun coremlcompiler compile` and writes the checksums.

`scripts/standin_catalogue.py` is a 60-thing stand-in written before the real catalogue arrived. Nothing in `out/` uses it.

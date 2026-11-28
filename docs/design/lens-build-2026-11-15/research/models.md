# On-device item recognition: model, Apple framework and test-set research (14 Nov 2026)

Reading key: **[page]** = I fetched and read the page (the fetch tool summarises pages with a small model, so figures are as reported by it, not eyeballed). **[snippet]** = web-search result summary only. No model or dataset files were downloaded.

## Headline findings

1. **Every Apple MobileCLIP and MobileCLIP2 weight set is research-only. It cannot ship in the App Store app.** The weights licence excludes "any commercial exploitation, product development or use in any commercial product or service". A free app still counts as a product. This rules out S0/S1/S2/B/BLT and MobileCLIP2.
2. Permissively licensed options exist: OpenAI CLIP ViT-B/32 (MIT), OpenCLIP LAION-2B ViT-B/32 (MIT), TinyCLIP (MIT), SigLIP 2 (Apache-2.0).
3. Foundation Models image input is **iOS 27.0 only**. Not available on any iOS 26.x release. App minimum is iOS 26, so it would need an availability gate.
4. The Simulator is unreliable for Vision classification and Core ML. Plan to verify on a physical iPhone.
5. Best no-login real-photo test set: TrashNet on Hugging Face (MIT) but material-level classes only. Best item-level set is Kaggle (login needed).

---

## 1. Apple MobileCLIP / MobileCLIP2

### 1a. Core ML packages

Repository: https://huggingface.co/apple/coreml-mobileclip [page: https://huggingface.co/apple/coreml-mobileclip/tree/main and card]. It contains **v1 only** (S0, S1, S2, BLT). There are no MobileCLIP2 Core ML packages in it. The GitHub README does not link Core ML files for MobileCLIP2 [page: https://github.com/apple/ml-mobileclip]. The `ml-mobileclip` tree has no Core ML export script, only an `ios_app/` folder and a `mobileclip2/` folder with PyTorch/open_clip configs [page: https://api.github.com/repos/apple/ml-mobileclip/git/trees/main?recursive=1].

The repo is 799 MB in total. Packages are folders named `<name>.mlpackage`, each holding `Manifest.json`, `Data/com.apple.CoreML/model.mlmodel` and `Data/com.apple.CoreML/weights/weight.bin`.

weight.bin sizes (bytes), from the HF tree API [page: https://huggingface.co/api/models/apple/coreml-mobileclip/tree/main?recursive=true]:

| Variant | Image encoder weight.bin | Text encoder weight.bin |
|---|---|---|
| S0 | 22,717,696 (21.7 MiB) | 84,871,616 (80.9 MiB) |
| S1 | 42,921,984 (40.9 MiB) | 126,866,880 (121 MiB) |
| S2 | 71,397,632 (68.1 MiB) | 126,866,880 |
| BLT (B-LT) | 172,707,392 (164.7 MiB) | 126,878,848 |

The S0 image package's model.mlmodel is 153,260 bytes and its Manifest.json 617 bytes [page: https://huggingface.co/api/models/apple/coreml-mobileclip/tree/main/mobileclip_s0_image.mlpackage?recursive=true]. Other variants' graph files were not listed individually; they are small.

Direct download pattern (HF standard, not tested): `https://huggingface.co/apple/coreml-mobileclip/resolve/main/mobileclip_s0_image.mlpackage/Data/com.apple.CoreML/weights/weight.bin`. The card gives `huggingface-cli download --local-dir models apple/coreml-mobileclip` [page]. HF hosts no S0-only archive; you fetch the package folder files.

For MobileCLIP2 there are only PyTorch checkpoints: `hf download apple/MobileCLIP2-$model` for S0, S2, B, S3, L-14, S4 [page: https://github.com/apple/ml-mobileclip]. A Core ML conversion would be your own work, and the licence still forbids shipping it.

### 1b. Licence of the weights

| | Code | Weights | Data |
|---|---|---|---|
| Name | MIT | "Apple Machine Learning Research Model License Agreement" (HF tag `apple-amlr`; the coreml repo card shows `apple-ascl`) | CC-BY-NC-ND |
| Source | [page: https://github.com/apple/ml-mobileclip] | [page: https://github.com/apple/ml-mobileclip/blob/main/LICENSE_MODELS ; https://huggingface.co/apple/MobileCLIP2-S0/blob/main/LICENSE ; tags at https://huggingface.co/apple/MobileCLIP-S0, https://huggingface.co/apple/MobileCLIP2-S0] | [page] |

- Licence text link: https://github.com/apple/ml-mobileclip/blob/main/LICENSE_MODELS (the raw `LICENSE_weights_data` path 404s).
- **Verdict: not permitted in a free App Store app.** Grant is limited to "non-commercial scientific research and academic development activities". The decisive clause: the definition "does not include any commercial exploitation, product development or use in any commercial product or service" (HF MobileCLIP2-S0 LICENSE page, [page]). Model derivatives (quantised or converted weights) are also research-only. The grant is personal, non-transferable and revocable.
- v1 and MobileCLIP2 use the same licence name. v1 is covered by the GitHub LICENSE_MODELS [page]; v1's HF tag is `apple-amlr` on apple/MobileCLIP-S0, and the coreml repo card says `apple-ascl` with no licence file in its listing [page]. The coreml repo discrepancy is worth treating as "unclear", not as permissive.
- Caveat: I read the licence through a summarising fetch, not the raw text. A human should read LICENSE_MODELS before relying on it, but the research-only wording appeared consistently on three fetches.

### 1c. Technical facts

| | Value | Source |
|---|---|---|
| Image size | S0/S1/S2: 256x256; BLT: 224x224 (iOS app); MobileCLIP2-S0 config `image_size: 256` | [page: https://raw.githubusercontent.com/apple/ml-mobileclip/main/ios_app/MobileCLIPExplore/Models.swift ; .../mobileclip2/model_configs/MobileCLIP2-S0.json] |
| Embedding dim | 512 (MobileCLIP2-S0 config; other variants not individually read) | [page: model_configs/MobileCLIP2-S0.json] |
| Text context | 77, vocab 49,408, width 512, 12 layers, 8 heads, `no_causal_mask: true` | [page: same config] |
| Tokenizer | CLIP BPE (`clip-vocab.json` + `clip-merges.txt`, GPT-2 byte encoder) | [page: ios_app tree] |
| Preprocessing | iOS app: centre-crop square, resize to target size, 32ARGB pixel buffer. Normalisation is not visible in the Swift file; per-model details (mean/std) not verified | [page: ZSImageClassification.swift] |
| Text input shape | `[1,77]` Int32 | [page: ZSImageClassification.swift] |

Accuracy and latency (iPhone 12 Pro Max, ms image + text) [page: https://github.com/apple/ml-mobileclip]:

| Model | Params img+txt (M) | Latency (ms) | IN-1k zero-shot |
|---|---|---|---|
| MobileCLIP-S0 | 11.4+42.4 | 1.5+1.6 | 67.8 |
| S1 | 21.5+63.4 | 2.5+3.3 | 72.6 |
| S2 | 35.7+63.4 | 3.6+3.3 | 74.4 |
| B | 86.3+63.4 | 10.4+3.3 | 76.8 |
| B-LT | 86.3+63.4 | 10.4+3.3 | 77.2 |
| MobileCLIP2-S0 | 11.4+63.4 | 1.5+3.3 | 71.5 |
| MobileCLIP2-S2 | 35.7+63.4 | 3.6+3.3 | 77.2 |
| MobileCLIP2-B | 86.3+63.4 | 10.4+3.3 | 79.4 |
| MobileCLIP2-S3 | 125.1+123.6 | 8.0+6.6 | 80.7 |
| MobileCLIP2-S4 / L/14 | 321.6 / 304.3 + 123.6 | 19.6 / 57.9 + 6.6 | 81.9 |

(There is no MobileCLIP2-S1. v1 also has S3/L-14/S4 PyTorch checkpoints.)

### 1d. Offline text embeddings on a Mac

- The sample app `ios_app/MobileCLIPExplore/` includes Swift tokenizer code: `Tokenizer/CLIPTokenizer.swift`, `Tokenizer/GPT2ByteEncoder.swift`, `Tokenizer/Utils.swift`, and vocab files `Resources/clip-vocab.json`, `Resources/clip-merges.txt`. Also `Models.swift`, `ZSImageClassification.swift`, `Prompt.swift` [page: GitHub tree]. The app needs iOS 17.2+ and takes models in `MobileCLIPExplore/MobileCLIPExplore/Models` [page: https://github.com/apple/ml-mobileclip/blob/main/ios_app/README.md].
- So the text encoder could be run in Swift or on a Mac with that tokenizer. Python route for v1/v2 PyTorch: `conda create -n clipenv python=3.10`, `pip install -e .`; for MobileCLIP2 also clone open_clip, apply `mobileclip2/open_clip_inference_only.patch`, `pip install -e .` and `pip install git+https://github.com/huggingface/pytorch-image-models`; `hf download apple/MobileCLIP2-S0` [page: https://github.com/apple/ml-mobileclip]. Moot for shipping, since the licence forbids it, but fine for private benchmarking.

---

## 2. Alternatives with permissive licences

| Model | Licence of weights | Image encoder size | Zero-shot IN-1k | Ready Core ML? | Sources |
|---|---|---|---|---|---|
| OpenAI CLIP ViT-B/32 | MIT (repo LICENSE) | 175,712,384 B fp16 in Core ML export (about 88 MB at 8-bit, about 44 MB at 4-bit; my arithmetic, not tested) | not read | Yes, third-party: https://huggingface.co/ddtfzco/decluttr-clip-vit-b32-coreml (card says MIT, 224x224, text `[1,77]` Int32, outputs L2-normalised 512-d, includes `vocab.json` 961,143 B and `merges.txt` 524,619 B, text encoder 126,878,848 B, total 303 MB) | [page: https://raw.githubusercontent.com/openai/CLIP/main/LICENSE ; ddtfzco card and tree] |
| OpenCLIP ViT-B/32 LAION-2B | MIT (HF card) | 175,712,384 B fp16; text 126,881,920 B | 66.6 | Yes, third-party: https://huggingface.co/suhunhan95/sukurini-models (MIT, normalisation built in, feed raw 0-255 RGB 224x224, outputs not normalised) | [page: https://huggingface.co/laion/CLIP-ViT-B-32-laion2B-s34B-b79K ; sukurini card] |
| TinyCLIP ViT-40M/32 Text-19M (LAION-400M) | MIT (HF metadata; repo LICENSE is MIT, Microsoft) | 40M params, so about 80 MB fp16 or about 40 MB at 8-bit (arithmetic, not verified) | 59.8 | None found (not specifically searched; PyTorch/safetensors only on the card) | [page: https://huggingface.co/wkcn/TinyCLIP-ViT-40M-32-Text-19M-LAION400M ; https://raw.githubusercontent.com/wkcn/TinyCLIP/main/LICENSE] |
| TinyCLIP ViT-22M/32 Text-10M (LAION-400M) | MIT (assumed same repo; per-model card not read) | 22M params, about 44 MB fp16 | 53.7 | None found | [page: https://github.com/wkcn/TinyCLIP] |
| TinyCLIP ViT-8M/16 Text-3M (YFCC-15M) | MIT | 23.4M total params on the HF card | 41.1 (too weak) | None found | [page: https://huggingface.co/wkcn/TinyCLIP-ViT-8M-16-Text-3M-YFCC15M] |
| SigLIP 2 (google) | Apache-2.0 | Smallest is base (the collection has no small): base patch16-224/256/384/512, patch32-256, naflex; card says 0.4B params for base-patch16-224 including text, so the image tower is well over 60 MB | not read | A so400m Core ML image encoder exists (https://huggingface.co/antonlnz/siglip2-so400m-image-coreml [snippet only]) but is far too large | [page: https://huggingface.co/google/siglip2-base-patch16-224 ; https://huggingface.co/collections/google/siglip2-67b5dcef38c175486e240107] |

Notes:
- The text encoder need not ship. With a fixed catalogue, compute label embeddings on a Mac and bundle only the image encoder plus a small embedding table. That makes the image encoder the only size that matters.
- The LAION CLIP card says "any deployed use, commercial or not, is currently out of scope" and warns against industrial use. That is the model authors' intended-use statement, not the MIT grant. Legal risk is low but nonzero. The OpenAI CLIP card was not read. TinyCLIP was trained on LAION-400M or YFCC-15M, so the same data caveat probably applies (not read).
- Apple newer on-device recognition: Core AI (iOS 27+) is a runtime, not a model; `apple/coreai-models` is BSD-3 for the repo, with no per-model licences stated and no catalogue read [page: https://developer.apple.com/documentation/coreai.md ; https://github.com/apple/coreai-models]. I found no Apple open-vocabulary classifier that is commercially licensed.

---

## 3. Apple frameworks on iOS 26.x/27

### Foundation Models and images

- iOS 26.x: `SystemLanguageModel` is "the on-device text foundation model", abstract "capable of text generation tasks". The doc does not mention image input. Model versions are 26.0-26.3, 26.4, 27.0 [page: https://developer.apple.com/tutorials/data/documentation/foundationmodels/systemlanguagemodel.json].
- Image input is the `Attachment` struct, **introduced in iOS/iPadOS/macOS/visionOS/Mac Catalyst/tvOS/watchOS 27.0** [page: https://developer.apple.com/tutorials/data/documentation/foundationmodels/attachment.json]. Article "Analyzing images with multimodal prompting" shows `LanguageModelSession`, `Attachment(cgImage)`, `@Generable enum` for fixed-label classification with `.greedy` sampling [page: https://developer.apple.com/documentation/foundationmodels/analyzing-images-with-multimodal-prompting.md]. WWDC26 session 241: vision support is part of the new on-device model; any image size; larger images cost more tokens [page: https://developer.apple.com/videos/play/wwdc2026/241/].
- **Conclusion: not available on any iOS 26.x release.** Needs iOS 27 plus an Apple Intelligence-capable device. The apps's iOS 26.0 floor would need an `#available(iOS 27, *)` gate.
- Devices and regions: Apple's docs say availability depends on "whether the device and region support Apple Intelligence" and direct readers to Apple's site; no device or region list is on the page [page: systemlanguagemodel.json]. A Callstack blog says the vision-capable model is limited to higher-end devices (a secondary source, not Apple) [page: https://callstack.com/blog/on-device-ai-after-wwdc-2026-whats-new]. Exact device list not verified.
- Not suited to a camera-frame loop: the on-device context is 4K tokens (secondary source: https://blakecrosley.com/blog/foundation-models-image-input-ios-27 [page]) and images cost tokens and latency.

### Vision and Core ML APIs for custom labels

- I found no new iOS 26 or 27 Vision or Core ML API for open-vocabulary or custom-label classification. WWDC26 Vision news found: tap-to-segment, Vision on watchOS, `OCRTool`/`BarcodeReaderTool` [snippet: search result for https://developer.apple.com/videos/play/wwdc2026/287/; the page itself I read was the visionOS session and did not mention Vision APIs, so this is a search snippet only]. The Vision documentation index page returned only a title.
- New: **Core AI** framework (`.aimodel`), iOS 27.0+, Xcode 27+ [page: https://developer.apple.com/documentation/coreai.md ; https://github.com/apple/coreai-models]. It replaces nothing you need on iOS 26. Core ML still applies for iOS 26.

### Simulator

- No Apple page states Core ML or Vision support for the Simulator outright. Evidence:
  - Apple forum thread, `ClassifyImageRequest` fails in Simulator with "Failed to create espresso context"; the legacy `VNClassifyImageRequest` ran but returned wrong results, only in Simulator. A DTS engineer quoted Apple's guidance that some hardware features are not available in Simulator and to test on a real device (Feb 2025) [page: https://developer.apple.com/forums/thread/773992].
  - Core ML in Simulator gave different outputs per call for identical input on M1; an Apple staff member said "does sound like a bug in the simulator". The poster used `.cpuOnly` in the Simulator and `.all` on device [page: https://developer.apple.com/forums/thread/712557].
  - "The Vision request does not work in simulator with Error Could not create inference context" (https://developer.apple.com/forums/thread/764948), "Could not create inference context" (https://developer.apple.com/forums/thread/696714): [snippet only]. A forum answer said the Neural Engine is not supported in the Simulator [snippet].
  - `VNGenerateForegroundInstanceMaskRequest`: a poster found it is not supported on CPU and so will not run in the Simulator [snippet only, thread not opened; search result summary].
- Practical reading: set `computeUnits = .cpuOnly` for the Simulator, expect Vision's built-in classification and foreground-mask requests to fail or be wrong, and verify accuracy and latency on a physical iPhone. These threads date from 2022-2025; I found nothing about Xcode 26.3 specifically.

---

## 4. Test sets of real photographs

| Dataset | Licence | Images | Classes | Download size | Login? | Photos | Sources |
|---|---|---|---|---|---|---|---|
| **Recyclable and Household Waste Classification** (Alistair King, Kaggle) | MIT per the Kaggle API summary (not shown on the page itself; hyper.ai mirror states no licence) | 15,000 PNG, 256x256, 500 per class, 250 `default` (studio-style) + 250 `real_world` (bins, ground, clutter) | 30 item-level classes; the full list was not retrievable; pages mention bottles, cans, cutlery, food scraps, clothing, footwear etc. and I could not confirm "batteries" (none of the pages named it) | 965,231,102 B (Kaggle API) or 919 MB (hyper.ai) | Kaggle needs an account; hyper.ai mirror needs signup/torrent; no HF mirror found | Both studio and real surroundings | [page: https://www.kaggle.com/api/v1/datasets/view/alistairking/recyclable-and-household-waste-classification ; https://hyper.ai/en/datasets/32410 ; page: kaggle HTML returned title only] |
| **Garbage Dataset (GD)** | CC BY 4.0 (arXiv page) | 12,259 JPEG | 10: metal, glass, biological, paper, **battery**, trash, cardboard, shoes, clothes, plastic | about 1.12 GB | Kaggle: https://www.kaggle.com/datasets/sumn2u/garbage-classification-v2 | Mixed: app photos on neutral backgrounds plus web images; many backgrounds | [page: https://arxiv.org/html/2602.10500] |
| **TrashNet** `garythung/trashnet` | MIT | 5,054 | 6 materials (cardboard visible; others not listed on the card: classic TrashNet is cardboard, glass, metal, paper, plastic, trash) | `dataset-resized.zip` 42.8 MB; `dataset-original.zip` 3.63 GB | No (HF) | Studio (white background; my knowledge, the card is empty) | [page: https://huggingface.co/datasets/garythung/trashnet ; .../tree/main] |
| **TrashBusters/combined** (merge of TrashNet + household garbage + others) | MIT | 29,849 (train 20,894 / val 4,477 / test 4,478) | 6 materials: cardboard, glass, metal, paper, plastic, trash | 2.07 GB | No | Mix including "real-world test images" from the King set; original dataset names and labels are kept in metadata fields, so item-level labels may be recoverable | [page: https://huggingface.co/datasets/TrashBusters/combined] |
| **RealWaste** (UCI 908) | CC BY 4.0 | 4,752 at 524x524 | 9: cardboard, food organics, glass, metal, misc trash, paper, plastic, textile trash, vegetation | 656.6 MB | No (direct zip path `/static/public/908/realwaste.zip` on archive.ics.uci.edu, or `ucimlrepo` id 908) | Real: landfill reception conditions; material level | [page: https://archive.ics.uci.edu/dataset/908/realwaste] |
| **TACO** | Repo says MIT but the licence for images/annotations is not stated; Roboflow copies claim CC BY 4.0 | growing (1,500 images/4,784 annotations in the 2020 paper) | 60 categories (not read from an official page; Roboflow snippets show paper_cup, foam_cup, food_can, glass_jar, plastic_lid ...) | Zesky665 HF mirror 5.61 GB, 3,000 rows, MIT | HF mirror: no | In the wild (litter outdoors), detection/segmentation labels | [page: https://github.com/pedropro/TACO ; https://huggingface.co/datasets/Zesky665/TACO ; snippet: Roboflow] |
| **Garbage Classification (12 classes)** (Mostafa Abla, Kaggle) | not verified | 15,150 (15,870 in an "enhanced" variant) | 12 (battery, biological, brown-glass, cardboard, clothes, green-glass, metal, paper, plastic, shoes, trash, white-glass) | not verified | Kaggle; no HF mirror found | Web-scraped; card warns clothes and shoes may not reflect real garbage | [snippet: https://huggingface.co/kendrickfff/my_resnet50_garbage_classificationv1.2 ; baselight listing] |
| ud-smart-city/garbage-classification | CC BY-NC-ND 4.0 | 100 rows visible | bin fullness, not item classes | 608 MB | No | Sample only, not usable | [page: https://huggingface.co/datasets/ud-smart-city/garbage-classification] |

Assessment:
- For item-level accuracy (cups, jars, cans, bottles, food scraps, cartons), the King dataset is the only one that matches, and its `real_world` half (250 per class) is exactly the honest-test slice. It needs a Kaggle account.
- For battery photos use GD (CC BY 4.0, Kaggle) or the 12-class set (licence unverified).
- With no login at all: RealWaste (UCI, CC BY 4.0, real photos, material-level) and TrashNet (HF, MIT, studio, material-level). Neither names cups or batteries. TACO via HF has item-level labels (cups, cans, jars), real outdoor litter, but is a detection set and its licence is unclear.

---

## Recommendation

- **Do not use MobileCLIP/MobileCLIP2 in the shipped app** (research-only weights).
- **Primary**: OpenCLIP/OpenAI CLIP ViT-B/32 image encoder (MIT). Ready Core ML exists but third-party (175.7 MB fp16, so palettize to 8-bit about 88 MB or 4-bit about 44 MB; not tested for accuracy loss). Precompute label embeddings on the Mac; do not ship the text encoder.
- **Smaller fallback**: TinyCLIP ViT-40M/32 (MIT, 59.8% IN-1k, about 40 MB at 8-bit); no Core ML package found, so you would convert it with coremltools.
- Measure on the King `real_world` photos (plus GD for batteries), run on a device.

## What I could not verify

- The raw text of LICENSE_MODELS (read via summaries only); the coreml-mobileclip repo has no licence file listed and its card says `apple-ascl`, which I did not resolve.
- MobileCLIP per-variant preprocessing (mean/std), embedding dim for variants other than MobileCLIP2-S0, and sizes of the MobileCLIP2 weights (no Core ML exists).
- File sizes for TinyCLIP weights and any Core ML TinyCLIP, and OpenAI CLIP ViT-B/32 IN-1k accuracy.
- The 8-bit/4-bit size and accuracy estimates (arithmetic only).
- The 30 class names of the King dataset and its licence as displayed on Kaggle (the Kaggle HTML page returned only a title; MIT came from the Kaggle API endpoint through a summary).
- Garbage Classification (12 classes) licence and download size; TACO class count and image licence; whether TrashNet photos are on a white background (card is empty).
- Which devices and regions support the iOS 27 on-device vision model (no Apple list found).
- Whether Core ML or Vision work in the Xcode 26.3 Simulator; evidence is from forum threads of 2022-2025. The `VNGenerateForegroundInstanceMaskRequest` Simulator claim and the Vision tap-to-segment item are snippet-level.
- Apple's Vision documentation index could not be read (page rendered only a title); absence of a new open-vocabulary Vision API is "not found", not proven.

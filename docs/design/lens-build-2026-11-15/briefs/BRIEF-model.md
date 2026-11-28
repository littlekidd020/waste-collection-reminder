# Brief: a recognition model for Sort

The Sort tab of Bin Day NZ names a household thing from a camera frame, entirely on the phone. Apple's stock classifier is too weak (it has no label for batteries and cannot name a takeaway cup). Your job is to produce an image-text embedding model that can ship in the app, with honest accuracy numbers, and hand it over ready to bundle.

The owner has agreed to these downloads, into the scratch folder only: model weights from Hugging Face (TinyCLIP ViT-40M/32 and OpenAI CLIP ViT-B/32, about 1 GB together), Python conversion tools from PyPI in a private environment (about 1.5 GB), and test photographs. Download nothing else, and nothing from an uploader who is not the model's own publisher.

Read first:
- `<scratch>/lens/SPEC.md` (the shared spec; `<scratch>` is defined there).
- `<scratch>/lens/research/models.md` (candidates, licences, sizes; read all of it).
- `Packages/LensCore/Sources/LensCore/LensAPI.swift` and the catalogue under `Packages/LensCore/Sources/LensCore/Resources/` in the repo (`/Users/kexinli/My Drive/AI Projects/waste collection reminder`), for the things to recognise and their English recognition prompts. Another engineer owns that package: read it, never edit it.

Work only inside `<scratch>/lens/ml/`. Do not touch the repo.

## What to do
1. **Environment.** A private Python environment under `<scratch>/lens/ml/venv` (`uv` is at `/Users/kexinli/.local/bin/uv`; the system Python is 3.14, which the conversion tools may not support, so check which Python and PyTorch versions coremltools supports and pin to those). Look up the current coremltools documentation for converting and compressing models rather than relying on memory.
2. **Weights.** Fetch each candidate from its publisher's own repository. Read and keep a copy of each licence. Confirm the licence covers the weights and allows shipping in a free App Store app; if it does not, stop using that model and say so. Record a SHA-256 for every file you download.
3. **Convert the image encoder** to a Core ML program (deployment target iOS 17). Bake the preprocessing into the model so the app only supplies an RGB picture at the model's input size: wrap the encoder so that resizing aside, normalisation (the model's own mean and standard deviation) and the final L2 normalisation happen inside it. The text encoder does not ship.
4. **Check the conversion.** On at least 50 real photographs, compare the Core ML embedding with the original PyTorch embedding: report mean and minimum cosine similarity. Below 0.99 mean means something in preprocessing is wrong; find it before going on.
5. **Compress.** Produce float16, 8-bit and smaller palettised variants. For each: file size on disk, cosine similarity to the original, and accuracy on the test sets.
6. **Label embeddings.** A script that reads the catalogue's English prompts and writes one embedding per thing (the normalised mean over its prompts in several templates such as "a photo of {}", "a close-up photo of {}", "{} on a kitchen bench", "a hand holding {}"), plus a small set of "nothing here" prompts (an empty bench, a floor, a wall, a hand, a blurry photo). Output: a little-endian Float32 table and a JSON index (thing ids in row order, dimension, model name, logit scale, which rows are "nothing here"). The script must be re-runnable whenever the catalogue changes, in under a minute.
7. **Measure honestly** on the test sets under `<scratch>/lens/testset/` (see its `README.md`; another agent is assembling it and it may arrive while you work, so begin with steps 1 to 5). Report top-1 and top-3 accuracy by thing, and whether the final **bin** was right, for each candidate and variant. Then find the confidence rule (probability and margin over the runner-up) at which confident answers are right at least 95% of the time, and report what share of photos it answers. Say plainly what the test photos are and are not: they are cleaner than a dim kitchen.
8. **Choose.** Recommend one model and variant at about 45 MB or less, or say that none is good enough. Compile it (`xcrun coremlcompiler compile`) and leave in `<scratch>/lens/ml/out/`: the compiled model folder, the embedding table and index, the licence text to ship with it, and `REPORT.md`.

## REPORT.md
Environment and exact versions; every download with URL, size, licence and hash; the conversion check; the size and accuracy table; the confidence rule; the recommendation; latency of the chosen model on this Mac; what you could not verify; how to rebuild everything from scratch in order.

## Rules
- Keep everything under `<scratch>/lens/ml/`. Never run `rm -rf` on a path held in a shell variable.
- Unpack any archive in its own new empty folder, keep scripts elsewhere, and run Python that reads downloaded data with `-I`.
- No personal details in any request to an outside service; use a generic client name where one is asked for.
- If a step fails, report the failure and what you tried. Do not paper over it, and do not tune anything on the photos you then report accuracy on without saying so.

## Report back (under 350 words)
The recommendation with its size, licence and accuracy; the confidence rule and coverage; the conversion check; what is in `out/`; what you could not verify.

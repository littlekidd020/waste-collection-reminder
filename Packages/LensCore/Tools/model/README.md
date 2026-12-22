# Rebuilding the recognition model

These are the scripts that converted the image encoder and built the label table, plus `REPORT.md` (the
measurements behind the choice). The weights and the Python environment are not in the repo.

You need a working folder with `weights/` (the TinyCLIP ViT-40M/32 checkpoint and the OpenAI CLIP tokenizer),
`licences/` and a Python environment with torch, open_clip, coremltools, numpy and Pillow. Point `LENS_ML` at it.
Run with `HF_HUB_OFFLINE=1` so nothing is fetched.

    export LENS_ML=/path/to/ml  HF_HUB_OFFLINE=1
    PY="$LENS_ML/venv/bin/python -I"
    T=Packages/LensCore/Tools/model
    M=Packages/LensCore/Sources/LensCore/Model

## Only the catalogue changed (the usual case)

A thing was added or removed, or its English `prompts` changed. `ModelTests.testTheLabelTableMatchesTheCatalogue`
fails until the table is rebuilt.

    $PY $T/embed_labels.py --model tinyclip-40m --catalogue Packages/LensCore/Sources/LensCore/Resources --out /tmp/labels
    cp /tmp/labels/LensLabels.f32 /tmp/labels/LensLabels.json $M/

Then run `python3 tools/convert_model.py` from `android/`, so the Android app gets the same table.

The "nothing here" prompts live in `embed_labels.py` (`NOTHING`). Then measure:

    swift run -c release lens-eval score <photos> --map <map.json>

## The model itself

`zsh $T/build_all.sh` runs everything in order (conversion, the variant probes, embeddings, evaluation, packaging);
`zsh $T/package.sh` alone compiles the chosen variant (tinyclip-40m pal8) into `$LENS_ML/out/`. Copy
`LensImageEncoder.mlmodelc` and both licence texts into `Model/`, then rebuild the reference pair, which the app
checks at load (cosine of at least 0.98):

    $PY $T/make_reference.py $T <a photo> $M $M/LensImageEncoder.mlmodelc

Then rebuild the label table as above and rerun the tests on the Mac and the Simulator.

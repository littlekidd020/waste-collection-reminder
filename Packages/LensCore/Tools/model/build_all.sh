#!/bin/zsh
# Rebuild everything from scratch, in order. Run from anywhere:  zsh Packages/LensCore/Tools/model/build_all.sh
# Needs network only for steps 1 and 2. Every file stays under <ml>.
set -euo pipefail
ML=${LENS_ML:?set LENS_ML to the working folder (weights/, work/, out/)}
SCRIPTS=${0:A:h}
CAT="/Users/kexinli/My Drive/AI Projects/waste collection reminder/Packages/LensCore/Sources/LensCore/Resources/catalog.json"
UV=/Users/kexinli/.local/bin/uv
export UV_CACHE_DIR=$ML/uvcache HF_HOME=$ML/hf UV_PYTHON_DOWNLOADS=never
cd $ML
PY="venv/bin/python -I"

# 1. Environment (Python 3.11.15, the uv-managed interpreter already on this Mac)
[[ -d venv ]] || $UV venv venv --python /Users/kexinli/.local/share/uv/python/cpython-3.11-macos-aarch64-none/bin/python3.11
VIRTUAL_ENV=$ML/venv $UV pip install torch==2.7.0 coremltools==9.0 transformers==4.57.6 safetensors==0.8.0 \
  huggingface_hub==0.36.2 pillow==13.0.0 scikit-learn==1.5.1 numpy==2.2.6

# 2. Weights, pinned to the commits used, then check hashes against SHA256SUMS
dl() { repo=$1; rev=$2; dir=$3; shift 3; mkdir -p weights/$dir
  for f in "$@"; do [[ -f weights/$dir/$f ]] || curl -sfL -A "generic-client/1.0" -o weights/$dir/$f "https://huggingface.co/$repo/resolve/$rev/$f"; done; }
dl wkcn/TinyCLIP-ViT-40M-32-Text-19M-LAION400M 95ec8197b3f2fe7f747865c61ca556cf0768b2f7 tinyclip-40m \
  README.md config.json preprocessor_config.json tokenizer.json model.safetensors
dl openai/clip-vit-base-patch32 3d74acf9a28c67741b2f4f2ea7635f0aaf6f0268 clip-vit-b32 \
  README.md config.json preprocessor_config.json tokenizer.json tokenizer_config.json special_tokens_map.json vocab.json merges.txt pytorch_model.bin
shasum -a 256 -c out/SHA256SUMS-downloads.txt

# 3-5. Convert, compress, check
export HF_HUB_OFFLINE=1
$PY $SCRIPTS/convert.py
$PY $SCRIPTS/convert_ios18.py
$PY $SCRIPTS/probe_mixed.py tinyclip-40m
$PY $SCRIPTS/probe_mixed.py clip-vit-b32
for m in tinyclip-40m clip-vit-b32; do $PY $SCRIPTS/embed_images.py $m fp32 fp16 int8-linear pal8 pal6 pal4 pal6-g16-ios18 pal4-g16-ios18 mix-conv8-lin6g16-ios18 mix-conv8-lin4g16-ios18 mix-conv8-lin4g4-ios18; done
for m in tinyclip-40m clip-vit-b32; do $PY $SCRIPTS/check_processor.py $m; done

# 6. Label embeddings (re-run this alone whenever the catalogue changes; about 10 s)
for m in tinyclip-40m clip-vit-b32; do $PY $SCRIPTS/embed_labels.py --model $m --catalogue "$CAT"; done

# 7. Measure
$PY $SCRIPTS/evaluate.py --catalogue "$CAT" --chosen tinyclip-40m:pal8

# 8. Ship set
zsh $SCRIPTS/package.sh

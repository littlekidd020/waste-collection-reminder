#!/bin/zsh
# Put the ship set in out/: compiled model, label table and index, licence, checksums.
# usage: zsh Packages/LensCore/Tools/model/package.sh [model] [variant]     (default: tinyclip-40m pal8)
set -euo pipefail
ML=${LENS_ML:?set LENS_ML to the working folder (weights/, work/, out/)}
SCRIPTS=${0:A:h}
MODEL=${1:-tinyclip-40m}
VARIANT=${2:-pal8}
cd $ML
mkdir -p out/build
# The bundle name the app looks for
rm -rf out/build/LensImageEncoder.mlpackage out/LensImageEncoder.mlmodelc
cp -R work/$MODEL/$VARIANT.mlpackage out/build/LensImageEncoder.mlpackage
xcrun coremlcompiler compile out/build/LensImageEncoder.mlpackage out/
cp work/$MODEL/LensLabels.f32 work/$MODEL/LensLabels.json out/
cp licences/TinyCLIP-LICENSE.txt out/LICENSE-TinyCLIP.txt
cp licences/openai-CLIP-LICENSE.txt out/LICENSE-OpenAI-CLIP.txt
(cd out && find LensImageEncoder.mlmodelc LensLabels.f32 LensLabels.json LICENSE-*.txt -type f -print0 | sort -z | xargs -0 shasum -a 256 > SHA256SUMS-out.txt)
du -sh out/LensImageEncoder.mlmodelc

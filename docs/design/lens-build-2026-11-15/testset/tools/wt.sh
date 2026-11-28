#!/bin/sh
S=/private/tmp/claude-501/-Users-kexinli-My-Drive-AI-Projects-waste-collection-reminder/521332a0-11cb-4a15-bb98-7a413713c2c4/scratchpad/lens/testset
while [ ! -f "$S/cand/$1/meta.json" ]; do sleep 5; done
python3 -I $S/tools/titles.py "$1" | cut -c1-80

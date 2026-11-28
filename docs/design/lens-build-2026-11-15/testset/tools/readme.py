import csv, os, collections
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys_labels = None
import importlib.util
spec = importlib.util.spec_from_file_location("fetch", os.path.join(ROOT,"tools","fetch.py")); f = importlib.util.module_from_spec(spec); spec.loader.exec_module(f)
rows = [r for r in csv.reader(open(os.path.join(ROOT,"commons","manifest.csv"))) if r and r[0]!="local_path"]
cnt = collections.Counter(r[1] for r in rows)
lic = collections.Counter(r[4] for r in rows)
done = [l for l in f.LABELS if l in cnt or os.path.isdir(os.path.join(ROOT,"cand",l))]
vetted = [l for l in f.LABELS if os.path.exists(os.path.join(ROOT,"commons",l))]
pending = [l for l in f.LABELS if l not in vetted]
low = [f"{l} ({cnt.get(l,0)})" for l in vetted if cnt.get(l,0) < 5]
notes = open(os.path.join(ROOT,"tools","notes.txt")).read() if os.path.exists(os.path.join(ROOT,"tools","notes.txt")) else ""
out = f"""# Sort test set (real photographs, built 14 to 15 Nov 2026)

STATUS: {"COMPLETE" if not pending else "IN PROGRESS: labels vetted in the order of the brief; " + str(len(vetted)) + " of " + str(len(f.LABELS)) + " done"}.
This file and `commons/manifest.csv` are regenerated as labels are finished. Labels not yet vetted have no folder.

Purpose: measure how often the Sort tab names a household thing correctly. Measuring only; nothing is trained on these and none ships in the app.

## What is in each folder
- `commons/<label>/NN.jpg`: Wikimedia Commons photographs, scaled copies about 800 px wide, one folder per label (folder names are the brief's labels). Total {len(rows)} photographs across {len(cnt)} labels. `commons/manifest.csv` has local path, label, Commons file page URL, author, licence, licence URL for every file.
- `trashnet/dataset-resized/<class>/`: TrashNet resized, 2,527 images, 6 material classes (cardboard 403, glass 501, metal 410, paper 594, plastic 482, trash 137). Materials, not things. Ignore `trashnet/__MACOSX/`. Licence: MIT, per the dataset card on Hugging Face (garythung/trashnet, `license: mit`); citation requested by the README: github.com/garythung/trashnet. Used as-is, not vetted photo by photo.
- `cand/`, `dl/`, `tools/`: working files (unvetted candidates, the TrashNet zip, scripts). NOT part of the test set; do not measure on `cand/`.

## Counts per label (Commons, vetted)
""" + "\n".join(f"- {l}: {cnt.get(l,0)}" for l in vetted) + f"""

Not yet vetted: {", ".join(pending) if pending else "none"}.
Labels with fewer than five photographs: {", ".join(low) if low else "none"}.

## Licences (Commons files)
""" + "\n".join(f"- {k}: {v}" for k,v in lic.most_common()) + """

Only public domain, CC0, CC BY and CC BY-SA files were kept (NC and ND excluded). CC BY and CC BY-SA need attribution if the images are ever shown or redistributed; the manifest has author and licence URL for that.

## How photographs were chosen and vetted
Candidates came from the Commons API (File namespace search, JPEG only, at least 800 px wide, licence filter above, titles screened for drawings, logos, museum pieces). About 16 candidates per label were downloaded at 800 px wide. Each candidate that was kept was opened and looked at, and kept only if the named thing is the main subject and a person would agree with the label at a glance. Rejected: drawings, diagrams, scans of flat covers, crowded shelves or collections, tiny subjects, extreme crops, people-centred pictures. Because the search ranks poorly for plain household nouns, many labels have few keepers; counts were not padded.

""" + notes + """
## Limits of the set
- Commons photographs are cleaner, better lit and more deliberate than a phone frame over a bin in a dim kitchen; expect accuracy here to be higher than in real use.
- Many items are branded, overseas packaging (US, EU, HK); few NZ-specific items.
- Several labels have only a handful of images, so per-label accuracy is noisy. Treat results as a rough ordering, not a precise rate.
- Near-duplicates were avoided but some labels have two angles of one object.
- Labels are one per image; many images contain other objects (a mug beside a carton, hands holding items).
- TrashNet classes are materials on plain backgrounds; it is a different task from item naming.
"""
open(os.path.join(ROOT,"README.md"),"w").write(out)
print(len(vetted), "labels vetted;", len(rows), "photos")

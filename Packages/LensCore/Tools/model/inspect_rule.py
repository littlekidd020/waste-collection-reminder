"""Print precision/coverage over a grid for one model:variant, with and without the out-of-catalogue photos."""
import sys, json
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np
import evaluate as ev
model, v = sys.argv[1].split(":")
items = json.loads(Path(sys.argv[2]).read_text())["items"]
keep = set(np.load(ev.WORK / model / f"emb-{v}.npz")["paths"].tolist())
r = ev.score(model, v, items, keep)
c, o = r["commons"], r["outside"]
print("outside photos, top guess and p1:")
for x in sorted(o, key=lambda x: -x["p1"]):
    print(f"  {x['label']:16s} {x['top'][0]:22s} p1={x['p1']:.2f} m={x['margin']:.2f}")
for pt in (0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9):
    for mt in (0.0, 0.2, 0.4, 0.6):
        s = [x for x in c if x["p1"] >= pt and x["margin"] >= mt]; so = [x for x in o if x["p1"] >= pt and x["margin"] >= mt]
        if s:
            print(f"p>={pt} m>={mt}: in-cat answered {len(s)}/{len(c)} prec {np.mean([x['top1'] for x in s]):.3f} bin {np.mean([x['bin'] for x in s]):.3f} | outside answered {len(so)}/{len(o)} | prec incl outside {np.mean([x['top1'] for x in s+so]):.3f}")

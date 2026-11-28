"""Measure every model and variant on the test photographs, against the real catalogue.

usage: venv/bin/python -I scripts/evaluate.py --catalogue <catalog.json> [--chosen tinyclip-40m:pal8]
Reads work/<model>/emb-<variant>.npz (embed_images.py) and work/<model>/LensLabels.* (embed_labels.py).
Writes work/eval.json and prints tables.

Scoring is what the app will do: p = softmax(logitScale * table . embedding) over every row,
including the "nothing here" rows. Top-1 is right when the top row is one of the label's accepted
things (testlabel_map.py); a "nothing here" win is wrong. Labels with no catalogue thing are left out
of accuracy and used only to count confident wrong answers.

Bin right: each thing has a set of possible main-part bins (more than one when the catalogue asks a
yes-or-no question). If the predicted thing has one possible bin, it is right when the truth's set is
exactly that bin. If the app would ask, it is right when every bin the truth can have is reachable
from the predicted thing's answers. TrashNet's truth bin is per class (testlabel_map.TRASHNET_BIN).
"""
import argparse
import json
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np

from common import MODELS, WORK
from testlabel_map import MAP, TRASHNET_BIN, material

VARIANTS = ["torch", "fp32", "fp16", "int8-linear", "pal8", "pal6", "pal4", "pal6-g16-ios18", "pal4-g16-ios18",
            "mix-conv8-lin6g16-ios18", "mix-conv8-lin4g16-ios18", "mix-conv8-lin4g4-ios18"]


def bins(outcome):
    if "parts" in outcome:
        return {outcome["parts"][0]["bin"]}
    return bins(outcome["yes"]) | bins(outcome["no"])


def bin_right(pred, truth):
    return pred == truth if len(pred) == 1 else truth <= pred


def softmax(z):
    z = z - z.max(1, keepdims=True)
    e = np.exp(z)
    return e / e.sum(1, keepdims=True)


def load(model, variant):
    d = np.load(WORK / model / f"emb-{variant}.npz")
    idx = json.loads((WORK / model / "LensLabels.json").read_text())
    table = np.frombuffer((WORK / model / "LensLabels.f32").read_bytes(), dtype="<f4").reshape(idx["rows"], idx["dim"])
    e = d["emb"] / np.linalg.norm(d["emb"], axis=1, keepdims=True)
    return d["paths"].tolist(), softmax(idx["logitScale"] * e @ table.T), idx


def score(model, variant, items, keep):
    paths, p, idx = load(model, variant)
    ids = idx["ids"]
    binset = {i["id"]: bins(i["outcome"]) for i in items}
    mat = {i["id"]: material(i) for i in items}
    order = np.argsort(-p, 1)
    res = {"commons": [], "outside": [], "trashnet": []}
    for k, path in enumerate(paths):
        if path not in keep:
            continue
        parts = path.split("/")
        top = [ids[j] for j in order[k, :3]]
        p1, p2 = float(p[k, order[k, 0]]), float(p[k, order[k, 1]])
        pb = binset.get(top[0], {"nothing"})
        row = {"path": path, "label": parts[1] if parts[0] == "commons" else parts[-2], "top": top, "p1": p1, "margin": p1 - p2}
        if parts[0] == "commons":
            ok = MAP.get(parts[1])
            if ok is None:
                continue
            if not ok:
                res["outside"].append(row | {"top1": False})
                continue
            res["commons"].append(row | {"top1": top[0] in ok, "top3": any(t in ok for t in top),
                                         "bin": bin_right(pb, binset[ok[0]])})
        elif parts[0] == "trashnet":
            cls = parts[-2]
            res["trashnet"].append(row | {"material": mat.get(top[0], "other") == cls if cls != "trash" else None,
                                          "bin": bin_right(pb, {TRASHNET_BIN[cls]})})
    return res


def mean(rows, k):
    v = [r[k] for r in rows if r[k] is not None]
    return float(np.mean(v)) if v else float("nan")


def rule_search(rows, outside, target=0.95, min_answered=10):
    """Grid point (p, margin) with precision >= target and the most answers. Confident answers on
    out-of-catalogue photos count as wrong."""
    allr = rows + outside
    p1 = np.array([r["p1"] for r in allr]); mg = np.array([r["margin"] for r in allr]); ok = np.array([r["top1"] for r in allr])
    inside = np.array([True] * len(rows) + [False] * len(outside))
    best = None
    for pt in np.round(np.arange(0.20, 0.991, 0.05), 2):
        for mt in np.round(np.arange(0.0, 0.91, 0.05), 2):
            sel = (p1 >= pt) & (mg >= mt)
            if sel.sum() < min_answered:
                continue
            prec = ok[sel].mean()
            cov = (sel & inside).sum() / max(1, inside.sum())
            if prec >= target and (best is None or cov > best["coverage"]):
                best = {"p": float(pt), "margin": float(mt), "precision": float(prec), "coverage": float(cov),
                        "answered": int(sel.sum())}
    return best


def apply_rule(rows, outside, rule):
    sel = [r for r in rows if r["p1"] >= rule["p"] and r["margin"] >= rule["margin"]]
    sel_out = [r for r in outside if r["p1"] >= rule["p"] and r["margin"] >= rule["margin"]]
    allsel = sel + sel_out
    return {"answered": len(sel), "of": len(rows), "coverage": len(sel) / max(1, len(rows)),
            "precision": float(np.mean([r["top1"] for r in sel])) if sel else None,
            "precisionCountingOutsideAsWrong": float(np.mean([r["top1"] for r in allsel])) if allsel else None,
            "binRightWhenAnswered": float(np.mean([r["bin"] for r in sel])) if sel else None,
            "outsideAnswered": len(sel_out), "outsideOf": len(outside)}


def halves(rows):
    byl = defaultdict(list)
    for x in rows:
        byl[x["label"]].append(x)
    return ([x for l in byl.values() for i, x in enumerate(l) if i % 2 == 0],
            [x for l in byl.values() for i, x in enumerate(l) if i % 2 == 1])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalogue", required=True)
    ap.add_argument("--chosen", default=None)
    a = ap.parse_args()
    items = json.loads(Path(a.catalogue).read_text())["items"]
    known = {i["id"] for i in items}
    bad = [t for v in MAP.values() for t in v if t not in known]
    assert not bad, f"test map names things not in the catalogue: {bad}"
    out = {"table": {}, "rules": {}}
    print(f"{'model:variant':40s} {'MB':>6s} | commons n top1  top3  bin  | trashnet n material bin")
    for model in MODELS:
        have = [v for v in VARIANTS if (WORK / model / f"emb-{v}.npz").exists()]
        keep = set.intersection(*[set(np.load(WORK / model / f"emb-{v}.npz")["paths"].tolist()) for v in have])
        for v in have:
            key = f"{model}:{v}"
            r = score(model, v, items, keep)
            c, t, o = r["commons"], r["trashnet"], r["outside"]
            pkg = WORK / model / f"{v}.mlpackage"
            mb = sum(f.stat().st_size for f in pkg.rglob("*") if f.is_file()) / 1e6 if pkg.exists() else None
            out["table"][key] = {"MB": mb, "commons": {"n": len(c), "top1": mean(c, "top1"), "top3": mean(c, "top3"), "bin": mean(c, "bin"),
                                                       "labels": len({x["label"] for x in c})},
                                 "outsideCatalogue": {"n": len(o)},
                                 "trashnet": {"n": len(t), "material": mean(t, "material"), "bin": mean(t, "bin")}}
            print(f"{key:40s} {mb or 0:6.1f} | {len(c):4d} {mean(c,'top1'):.3f} {mean(c,'top3'):.3f} {mean(c,'bin'):.3f} "
                  f"| {len(t):4d} {mean(t,'material'):.3f} {mean(t,'bin'):.3f}")
            ca, cb = halves(c); oa, ob = halves(o)
            # Rules are tuned on in-catalogue photos; out-of-catalogue photos are reported, not tuned on.
            ra, rb, rall = rule_search(ca, []), rule_search(cb, []), rule_search(c, [])
            out["rules"][key] = {
                "allRuleWithOutside": apply_rule(c, o, rall) if rall else None,
                "tunedOnEven": ra, "heldOutOdd": apply_rule(cb, ob, ra) if ra else None,
                "tunedOnOdd": rb, "heldOutEven": apply_rule(ca, oa, rb) if rb else None,
                "tunedOnAll": rall,
                "allRuleOnTrashnetBin": apply_rule([x | {"top1": x["bin"]} for x in t], [], rall) if rall else None,
            }
            if a.chosen == key:
                per = defaultdict(lambda: [0, 0, 0, 0])
                for x in c:
                    s = per[x["label"]]; s[0] += 1; s[1] += x["top1"]; s[2] += x["top3"]; s[3] += x["bin"]
                out["perThing"] = {k: {"n": s[0], "top1": s[1] / s[0], "top3": s[2] / s[0], "bin": s[3] / s[0]} for k, s in sorted(per.items())}
                conf = defaultdict(lambda: defaultdict(int))
                for x in c + o:
                    if not x["top1"]:
                        conf[x["label"]][x["top"][0]] += 1
                out["confusions"] = {k: dict(v) for k, v in conf.items()}
                pt = defaultdict(lambda: [0, 0, 0])
                for x in t:
                    s = pt[x["label"]]; s[0] += 1; s[1] += bool(x["material"]); s[2] += x["bin"]
                out["perTrashnet"] = {k: {"n": s[0], "material": s[1] / s[0] if k != "trash" else None, "bin": s[2] / s[0]} for k, s in sorted(pt.items())}
                out["chosen"] = key
    (WORK / "eval.json").write_text(json.dumps(out, indent=1))
    for k, v in out["rules"].items():
        print(k, json.dumps(v))


if __name__ == "__main__":
    main()

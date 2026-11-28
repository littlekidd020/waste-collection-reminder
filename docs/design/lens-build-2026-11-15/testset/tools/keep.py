# usage: keep.py "<label>" 1 3 5   (candidate numbers to keep). Rebuilds that label's folder and its manifest rows.
import csv, json, os, shutil, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
label = sys.argv[1]; nums = [int(x) for x in sys.argv[2:]]
meta = json.load(open(os.path.join(ROOT,"cand",label,"meta.json")))
out = os.path.join(ROOT,"commons",label); os.makedirs(out, exist_ok=True)
for f in os.listdir(out): os.remove(os.path.join(out,f))
mp = os.path.join(ROOT,"commons","manifest.csv")
rows=[]
if os.path.exists(mp):
    rows=[r for r in csv.reader(open(mp)) if r and r[1]!=label and r[0]!="local_path"]
for n,i in enumerate(nums,1):
    c=meta[i-1]; dst=os.path.join(out,"%02d.jpg"%n)
    shutil.copy(c["file"],dst)
    rows.append([os.path.relpath(dst,os.path.join(ROOT,"commons")),label,c["page"],c["author"],c["licence"],c["licurl"]])
rows.sort(key=lambda r:(r[1],r[0]))
with open(mp,"w",newline="") as f:
    w=csv.writer(f); w.writerow(["local_path","label","commons_file_page","author","licence","licence_url"]); w.writerows(rows)
print(label,len(nums))

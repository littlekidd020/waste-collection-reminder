import json,sys,os
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
for l in sys.argv[1:]:
    print("##",l)
    for i,c in enumerate(json.load(open(os.path.join(ROOT,"cand",l,"meta.json"))),1):
        print(i,c["title"][5:90])

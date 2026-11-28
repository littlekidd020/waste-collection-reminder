import json, os, re, sys, time, urllib.parse, urllib.request
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CAND = os.path.join(ROOT, "cand")
API = "https://commons.wikimedia.org/w/api.php"
UA = "LensTestSet/0.1"
LABELS = """glass jar; glass bottle; wine bottle; drinking glass; ceramic mug; ceramic plate; light bulb; plastic drink bottle; plastic milk bottle; shampoo bottle; spray bottle with trigger; yoghurt pot; ice cream tub; plastic meat tray; plastic bag; cling film; chip packet; bubble wrap; polystyrene foam packaging; takeaway coffee cup; milk or juice carton; aluminium drink can; steel food tin; aerosol can; aluminium foil; newspaper; magazine; envelope; cardboard box; pizza box; egg carton; paper towel roll; till receipt; banana skin; apple core; eggshells; coffee grounds; tea bag; bread; chicken bones; grass clippings; fallen leaves; AA batteries; button cell battery; mobile phone; charging cable; disposable vape; paint tin; gas canister; medicine blister pack; disposable nappy; t-shirt; pair of shoes; plastic toy; frying pan; cutlery; toothpaste tube; toothbrush; coat hanger; compact disc""".split("; ")
Q = {
 "glass jar":["glass jar","jam jar","mason jar empty"],
 "glass bottle":["glass bottle","empty glass bottle"],
 "milk or juice carton":["milk carton","juice carton","tetra pak carton"],
 "plastic milk bottle":["plastic milk bottle","milk jug plastic"],
 "spray bottle with trigger":["trigger spray bottle","spray bottle"],
 "yoghurt pot":["yoghurt pot","yogurt cup plastic"],
 "plastic meat tray":["polystyrene meat tray","meat tray packaging"],
 "chip packet":["crisps packet","potato chips bag","chip packet"],
 "polystyrene foam packaging":["polystyrene foam packaging","styrofoam packaging","expanded polystyrene packing"],
 "takeaway coffee cup":["disposable coffee cup","takeaway coffee cup paper cup"],
 "aluminium drink can":["aluminium drink can","soda can","beverage can"],
 "steel food tin":["tin can food","steel food can","canned food tin"],
 "aerosol can":["aerosol can","spray can"],
 "aluminium foil":["aluminium foil","aluminum foil roll"],
 "till receipt":["till receipt","cash register receipt","shopping receipt"],
 "banana skin":["banana peel","banana skin"],
 "apple core":["apple core","eaten apple core"],
 "eggshells":["eggshells","broken egg shell"],
 "coffee grounds":["coffee grounds","used coffee grounds"],
 "tea bag":["tea bag","teabag used"],
 "chicken bones":["chicken bones","chicken bone cooked"],
 "grass clippings":["grass clippings","lawn clippings"],
 "fallen leaves":["fallen leaves pile","autumn leaves ground"],
 "AA batteries":["AA batteries","AA battery"],
 "button cell battery":["button cell battery","coin cell battery","watch battery"],
 "mobile phone":["mobile phone","smartphone"],
 "charging cable":["USB cable","charging cable"],
 "disposable vape":["disposable vape","electronic cigarette disposable"],
 "paint tin":["paint tin","paint can"],
 "gas canister":["gas canister camping","butane gas canister","camping gas cartridge"],
 "medicine blister pack":["blister pack tablets","pill blister pack"],
 "disposable nappy":["disposable diaper","disposable nappy"],
 "pair of shoes":["pair of shoes","shoes"],
 "plastic toy":["plastic toy","plastic toys"],
 "frying pan":["frying pan","skillet pan"],
 "cutlery":["cutlery","knife fork spoon"],
 "toothpaste tube":["toothpaste tube","toothpaste"],
 "coat hanger":["coat hanger","clothes hanger"],
 "compact disc":["compact disc","CD-ROM disc"],
 "paper towel roll":["paper towel roll","kitchen roll"],
 "egg carton":["egg carton","egg box"],
 "pizza box":["pizza box"],
 "cardboard box":["cardboard box"],
 "ceramic mug":["ceramic mug","coffee mug"],
 "ceramic plate":["ceramic plate","white plate dinner plate"],
 "t-shirt":["t-shirt","tshirt folded"],
}
BADT = re.compile(r"museo|\bMET\b|DP\d{4}|rijksmuseum|statue|diagram|logo|drawing|illustration|icon|map|scheme|sketch|painting|museum|archaeolog|roman|ancient|vector|\.svg|\.png|\.gif|\.tif|\.pdf|\.djvu|\.webm|\.ogv", re.I)
def okic(lic):
    l = (lic or "").lower()
    if "nc" in l.split() or "-nc" in l or "nd" in l.split() or "-nd" in l: return False
    return ("public domain" in l or l.startswith("pd") or "cc0" in l or "cc by" in l or "cc-by" in l)
def api(params):
    params = dict(params, format="json", formatversion="2")
    req = urllib.request.Request(API+"?"+urllib.parse.urlencode(params), headers={"User-Agent":UA})
    for i in range(5):
        try:
            with urllib.request.urlopen(req, timeout=60) as r: return json.load(r)
        except Exception as e:
            time.sleep(5*(i+1))
    return {}
def strip(h): return re.sub(r"<[^>]+>","",h or "").strip()
def run(label, want=16, extra=None):
    d = os.path.join(CAND, label); os.makedirs(d, exist_ok=True)
    mf = os.path.join(d, "meta.json")
    prev = json.load(open(mf)) if os.path.exists(mf) else []
    if prev and not extra: return
    seen={c["title"] for c in prev}; pool=[]
    qs = extra if extra else Q.get(label,[label])+[label+" white background"]
    lists=[]
    for q in qs:
        j = api({"action":"query","generator":"search","gsrnamespace":"6","gsrsearch":q+" filetype:bitmap","gsrlimit":"40","prop":"imageinfo","iiprop":"url|mime|size|extmetadata","iiurlwidth":"800"})
        time.sleep(1.2)
        pages = sorted(j.get("query",{}).get("pages",[]), key=lambda p:p.get("index",0))
        L=[]
        for p in pages:
            t=p["title"]
            if t in seen or BADT.search(t): continue
            ii=(p.get("imageinfo") or [None])[0]
            if not ii or ii.get("mime")!="image/jpeg" or ii.get("width",0)<800 or not ii.get("thumburl"): continue
            em=ii.get("extmetadata",{})
            lic=em.get("LicenseShortName",{}).get("value","")
            if not okic(lic): continue
            L.append({"title":t,"page":ii["descriptionurl"],"thumb":ii["thumburl"],"author":strip(em.get("Artist",{}).get("value","")),"licence":lic,"licurl":em.get("LicenseUrl",{}).get("value","")})
        lists.append(L)
    out=[]
    k=0
    while len(out)<want and any(k<len(L) for L in lists):
        for L in lists:
            if k<len(L) and L[k]["title"] not in seen and len(out)<want:
                seen.add(L[k]["title"]); out.append(L[k])
        k+=1
    for c in out:
        i=len(prev)+out.index(c)+1
        fn=os.path.join(d,"%02d.jpg"%i); c["file"]=fn
        req=urllib.request.Request(c["thumb"],headers={"User-Agent":UA})
        for kk in range(4):
            try:
                with urllib.request.urlopen(req,timeout=60) as r: open(fn,"wb").write(r.read())
                break
            except Exception as e: time.sleep(6*(kk+1))
        time.sleep(1.0)
    json.dump(prev+out,open(mf,"w"),indent=1)
    print(label,len(out),flush=True)
if __name__=="__main__":
    for l in (sys.argv[1:] or LABELS): run(l)

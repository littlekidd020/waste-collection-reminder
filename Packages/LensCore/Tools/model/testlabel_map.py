"""Which catalogue things count as a correct answer for each test-set label (written by hand from the
catalogue's item ids; first id is the main one). Labels mapped to [] have no thing in the catalogue:
the right behaviour for those is to not answer confidently.
"""
MAP = {
    "glass jar": ["glass-jar"],
    "glass bottle": ["glass-bottle", "beer-bottle"],
    "wine bottle": ["wine-bottle"],
    "drinking glass": ["drinking-glass"],
    "ceramic mug": ["ceramic-mug"],
    "ceramic plate": ["crockery"],
    "light bulb": ["light-bulb"],
    "plastic drink bottle": ["soft-drink-bottle", "water-bottle", "juice-bottle"],
    "plastic milk bottle": ["milk-bottle"],
    "shampoo bottle": ["shampoo-bottle"],
    "spray bottle with trigger": ["cleaning-bottle", "trigger-spray"],
    "yoghurt pot": ["yoghurt-pot"],
    "ice cream tub": ["ice-cream-tub"],
    "plastic meat tray": ["meat-tray"],
    "plastic bag": ["plastic-bag", "bread-bag"],
    "cling film": ["cling-film"],
    "chip packet": ["chip-packet"],
    "bubble wrap": ["bubble-wrap"],
    "polystyrene foam packaging": ["polystyrene-packaging", "polystyrene-container", "polystyrene-tray"],
    "takeaway coffee cup": ["coffee-cup"],
    "milk or juice carton": ["milk-carton", "juice-carton"],
    "aluminium drink can": ["drink-can"],
    "steel food tin": ["food-tin"],
    "aerosol can": ["aerosol"],
    "aluminium foil": ["foil"],
    "newspaper": ["newspaper"],
    "magazine": ["magazine"],
    "envelope": ["envelope"],
    "cardboard box": ["cardboard-box"],
    "pizza box": ["pizza-box"],
    "egg carton": ["egg-carton"],
    "paper towel roll": ["paper-towel"],
    "till receipt": ["receipt"],
    "banana skin": ["banana-skin"],
    "apple core": ["apple-core"],
    "eggshells": ["eggshells"],
    "coffee grounds": ["coffee-grounds"],
    "tea bag": ["tea-bag"],
    "bread": ["bread"],
    "chicken bones": ["meat-scraps"],
    "grass clippings": ["grass-clippings"],
    "fallen leaves": ["leaves"],
    "AA batteries": ["aa-battery"],
    "button cell battery": ["button-battery"],
    "mobile phone": ["mobile-phone"],
    "charging cable": ["cable"],
    "disposable vape": ["vape"],
    "paint tin": ["paint-tin"],
    "gas canister": ["gas-bottle"],
    "medicine blister pack": ["medicines"],
    "disposable nappy": ["nappy"],
    "t-shirt": ["clothing"],
    "pair of shoes": ["shoes"],
    "plastic toy": ["toy"],
    "frying pan": ["pots-pans"],
    "cutlery": ["metal-cutlery"],  # Commons photos are metal cutlery: a no-rule thing
    "toothpaste tube": ["toothpaste-tube"],
    "toothbrush": ["toothbrush"],  # a manual toothbrush: a no-rule thing
    "coat hanger": ["coat-hanger"],
    "compact disc": ["cd-dvd"],
}

# TrashNet material for catalogue things (anything else is "other")
GLASS = "glass-jar glass-bottle wine-bottle beer-bottle drinking-glass broken-glass ovenware light-bulb".split()
CARDBOARD = "cardboard-box cereal-box pizza-box egg-carton".split()


def material(item):
    i, g = item["id"], item["group"]
    if i in GLASS:
        return "glass"
    if i in CARDBOARD:
        return "cardboard"
    return {"paper": "paper", "plastic": "plastic", "soft": "plastic", "metal": "metal"}.get(g, "other")


TRASHNET_BIN = {"cardboard": "recycling", "glass": "glass", "metal": "recycling", "paper": "recycling",
                "plastic": "recycling", "trash": "rubbish"}

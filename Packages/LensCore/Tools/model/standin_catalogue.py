"""STAND-IN catalogue, used only until the real LensCore catalogue JSON lands.

One thing per test-set label, with English recognition prompts written by the ML engineer, and a
rough bin class (recycling / rubbish / food / garden / dropoff) taken from the national rules
summary in research/nz-rules.md, for measuring "was the bin right". Glass counts as recycling.
Not sourced rule by rule; never ship this.

usage: venv/bin/python -I scripts/standin_catalogue.py   (writes work/standin-catalogue.json)
"""
import json
from pathlib import Path

R, U, F, G, D = "recycling", "rubbish", "food", "garden", "dropoff"
THINGS = [
    # id, test label, bin, prompts
    ("glass-jar", "glass jar", R, ["a glass jar", "an empty glass jam jar with a metal lid", "a clear glass food jar"]),
    ("glass-bottle", "glass bottle", R, ["a glass bottle", "an empty glass beer bottle", "a clear glass sauce bottle"]),
    ("wine-bottle", "wine bottle", R, ["a wine bottle", "an empty green glass wine bottle"]),
    ("drinking-glass", "drinking glass", U, ["a drinking glass", "a glass tumbler", "an empty water glass"]),
    ("ceramic-mug", "ceramic mug", U, ["a ceramic mug", "a coffee mug with a handle", "a china cup"]),
    ("ceramic-plate", "ceramic plate", U, ["a ceramic plate", "a china dinner plate", "a broken plate"]),
    ("light-bulb", "light bulb", U, ["a light bulb", "an LED light bulb", "an incandescent light bulb"]),
    ("plastic-drink-bottle", "plastic drink bottle", R, ["a plastic drink bottle", "an empty plastic water bottle", "a plastic soft drink bottle"]),
    ("plastic-milk-bottle", "plastic milk bottle", R, ["a plastic milk bottle", "a white plastic milk jug with a handle"]),
    ("shampoo-bottle", "shampoo bottle", R, ["a shampoo bottle", "a plastic bottle of shampoo or conditioner"]),
    ("spray-bottle", "spray bottle with trigger", R, ["a spray bottle with a trigger", "a plastic cleaning spray bottle"]),
    ("yoghurt-pot", "yoghurt pot", R, ["a yoghurt pot", "a plastic yoghurt container", "a small plastic yogurt cup"]),
    ("ice-cream-tub", "ice cream tub", R, ["an ice cream tub", "a plastic ice cream container"]),
    ("meat-tray", "plastic meat tray", R, ["a plastic meat tray", "a supermarket meat tray", "a black plastic food tray"]),
    ("plastic-bag", "plastic bag", U, ["a plastic bag", "a plastic shopping bag", "a crumpled plastic carrier bag"]),
    ("cling-film", "cling film", U, ["cling film", "a roll of plastic wrap", "crumpled clear plastic food wrap"]),
    ("chip-packet", "chip packet", U, ["a chip packet", "an empty bag of potato chips", "a crisp packet"]),
    ("bubble-wrap", "bubble wrap", U, ["bubble wrap", "a sheet of plastic bubble wrap"]),
    ("polystyrene", "polystyrene foam packaging", U, ["polystyrene foam packaging", "white styrofoam packing blocks", "a foam takeaway container"]),
    ("coffee-cup", "takeaway coffee cup", U, ["a takeaway coffee cup", "a paper coffee cup with a plastic lid", "a disposable coffee cup"]),
    ("carton", "milk or juice carton", D, ["a milk carton", "a juice carton", "a Tetra Pak drink carton"]),
    ("drink-can", "aluminium drink can", R, ["an aluminium drink can", "a soda can", "an empty beer can"]),
    ("food-tin", "steel food tin", R, ["a steel food tin", "a tin can of food", "an empty tin of baked beans"]),
    ("aerosol", "aerosol can", D, ["an aerosol can", "a spray can of deodorant", "an aerosol spray can"]),
    ("foil", "aluminium foil", D, ["aluminium foil", "a crumpled ball of tin foil", "a roll of kitchen foil"]),
    ("newspaper", "newspaper", R, ["a newspaper", "a folded newspaper", "a stack of newspapers"]),
    ("magazine", "magazine", R, ["a magazine", "a glossy magazine", "a pile of magazines"]),
    ("envelope", "envelope", R, ["an envelope", "a paper envelope", "a letter in an envelope"]),
    ("cardboard-box", "cardboard box", R, ["a cardboard box", "a brown cardboard shipping box", "a flattened cardboard box"]),
    ("pizza-box", "pizza box", R, ["a pizza box", "an open cardboard pizza box"]),
    ("egg-carton", "egg carton", R, ["an egg carton", "a cardboard egg carton", "a paper egg box"]),
    ("paper-towel-roll", "paper towel roll", U, ["a paper towel roll", "a roll of kitchen paper towels"]),
    ("receipt", "till receipt", U, ["a till receipt", "a paper shop receipt", "a long printed receipt"]),
    ("banana-skin", "banana skin", F, ["a banana skin", "a banana peel", "a brown banana peel"]),
    ("apple-core", "apple core", F, ["an apple core", "a half-eaten apple core"]),
    ("eggshells", "eggshells", F, ["eggshells", "broken egg shells", "cracked eggshells"]),
    ("coffee-grounds", "coffee grounds", F, ["coffee grounds", "used ground coffee", "a pile of spent coffee grounds"]),
    ("tea-bag", "tea bag", F, ["a tea bag", "a used tea bag"]),
    ("bread", "bread", F, ["bread", "a loaf of bread", "slices of bread"]),
    ("chicken-bones", "chicken bones", F, ["chicken bones", "leftover chicken bones", "a chicken carcass"]),
    ("grass-clippings", "grass clippings", G, ["grass clippings", "a pile of cut grass"]),
    ("leaves", "fallen leaves", G, ["fallen leaves", "a pile of autumn leaves", "dry leaves"]),
    ("aa-batteries", "AA batteries", D, ["AA batteries", "a pile of AA batteries", "alkaline batteries"]),
    ("button-battery", "button cell battery", D, ["a button cell battery", "a coin cell battery", "a small round watch battery"]),
    ("mobile-phone", "mobile phone", D, ["a mobile phone", "a smartphone", "an old cell phone"]),
    ("charging-cable", "charging cable", D, ["a charging cable", "a USB cable", "a phone charger cord"]),
    ("vape", "disposable vape", D, ["a disposable vape", "an e-cigarette", "a vape pen"]),
    ("paint-tin", "paint tin", D, ["a paint tin", "a can of paint", "an old paint can"]),
    ("gas-canister", "gas canister", D, ["a gas canister", "a camping gas canister", "a butane gas cylinder"]),
    ("blister-pack", "medicine blister pack", U, ["a medicine blister pack", "a blister pack of pills", "an empty tablet blister strip"]),
    ("nappy", "disposable nappy", U, ["a disposable nappy", "a disposable diaper"]),
    ("t-shirt", "t-shirt", D, ["a t-shirt", "an old t-shirt", "a folded cotton t-shirt"]),
    ("shoes", "pair of shoes", D, ["a pair of shoes", "old sneakers", "a pair of worn shoes"]),
    ("plastic-toy", "plastic toy", U, ["a plastic toy", "a broken plastic toy", "a child's plastic toy"]),
    ("frying-pan", "frying pan", D, ["a frying pan", "an old non-stick frying pan"]),
    ("cutlery", "cutlery", D, ["cutlery", "a metal fork and knife", "spoons and forks"]),
    ("toothpaste-tube", "toothpaste tube", U, ["a toothpaste tube", "an empty squeezed toothpaste tube"]),
    ("toothbrush", "toothbrush", U, ["a toothbrush", "an old plastic toothbrush"]),
    ("coat-hanger", "coat hanger", D, ["a coat hanger", "a wire coat hanger", "a plastic clothes hanger"]),
    ("compact-disc", "compact disc", U, ["a compact disc", "a CD", "a shiny DVD disc"]),
]

if __name__ == "__main__":
    out = Path(__file__).resolve().parent.parent / "work" / "standin-catalogue.json"
    items = [{"id": i, "name": {"en": label[0].upper() + label[1:]}, "testLabel": label, "bin": b, "prompts": p}
             for i, label, b, p in THINGS]
    out.write_text(json.dumps({"standIn": True, "items": items}, indent=1))
    print(out, len(items), "things")

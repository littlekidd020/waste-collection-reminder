# Sort test set (real photographs, built 14 to 15 Nov 2026)

STATUS: IN PROGRESS: labels vetted in the order of the brief; 59 of 60 done.
This file and `commons/manifest.csv` are regenerated as labels are finished. Labels not yet vetted have no folder.

Purpose: measure how often the Sort tab names a household thing correctly. Measuring only; nothing is trained on these and none ships in the app.

## What is in each folder
- `commons/<label>/NN.jpg`: Wikimedia Commons photographs, scaled copies about 800 px wide, one folder per label (folder names are the brief's labels). Total 228 photographs across 59 labels. `commons/manifest.csv` has local path, label, Commons file page URL, author, licence, licence URL for every file.
- `trashnet/dataset-resized/<class>/`: TrashNet resized, 2,527 images, 6 material classes (cardboard 403, glass 501, metal 410, paper 594, plastic 482, trash 137). Materials, not things. Ignore `trashnet/__MACOSX/`. Licence: MIT, per the dataset card on Hugging Face (garythung/trashnet, `license: mit`); citation requested by the README: github.com/garythung/trashnet. Used as-is, not vetted photo by photo.
- `cand/`, `dl/`, `tools/`: working files (unvetted candidates, the TrashNet zip, scripts). NOT part of the test set; do not measure on `cand/`.

## Counts per label (Commons, vetted)
- glass jar: 2
- glass bottle: 6
- wine bottle: 2
- drinking glass: 3
- ceramic mug: 6
- ceramic plate: 2
- light bulb: 3
- plastic drink bottle: 4
- plastic milk bottle: 2
- shampoo bottle: 5
- spray bottle with trigger: 5
- yoghurt pot: 2
- ice cream tub: 5
- plastic meat tray: 1
- plastic bag: 5
- cling film: 3
- chip packet: 3
- bubble wrap: 4
- polystyrene foam packaging: 4
- takeaway coffee cup: 7
- milk or juice carton: 1
- aluminium drink can: 5
- steel food tin: 4
- aerosol can: 4
- aluminium foil: 5
- newspaper: 2
- envelope: 4
- cardboard box: 4
- pizza box: 5
- egg carton: 5
- paper towel roll: 3
- till receipt: 3
- banana skin: 5
- apple core: 1
- eggshells: 2
- coffee grounds: 2
- tea bag: 5
- bread: 5
- chicken bones: 2
- grass clippings: 1
- fallen leaves: 5
- AA batteries: 6
- button cell battery: 5
- mobile phone: 2
- charging cable: 6
- disposable vape: 4
- paint tin: 3
- gas canister: 5
- medicine blister pack: 6
- disposable nappy: 3
- t-shirt: 3
- pair of shoes: 3
- plastic toy: 6
- frying pan: 6
- cutlery: 4
- toothpaste tube: 4
- toothbrush: 6
- coat hanger: 6
- compact disc: 3

Not yet vetted: magazine.
Labels with fewer than five photographs: glass jar (2), wine bottle (2), drinking glass (3), ceramic plate (2), light bulb (3), plastic drink bottle (4), plastic milk bottle (2), yoghurt pot (2), plastic meat tray (1), cling film (3), chip packet (3), bubble wrap (4), polystyrene foam packaging (4), milk or juice carton (1), steel food tin (4), aerosol can (4), newspaper (2), envelope (4), cardboard box (4), paper towel roll (3), till receipt (3), apple core (1), eggshells (2), coffee grounds (2), chicken bones (2), grass clippings (1), mobile phone (2), disposable vape (4), paint tin (3), disposable nappy (3), t-shirt (3), pair of shoes (3), cutlery (4), toothpaste tube (4), compact disc (3).

## Licences (Commons files)
- CC BY-SA 4.0: 108
- CC BY-SA 3.0: 30
- CC0: 27
- Public domain: 20
- CC BY 4.0: 15
- CC BY 2.0: 14
- CC BY-SA 2.0: 7
- CC BY 3.0: 3
- CC BY-SA 3.0 de: 2
- CC BY-SA 2.5: 1
- CC BY 3.0 br: 1

Only public domain, CC0, CC BY and CC BY-SA files were kept (NC and ND excluded). CC BY and CC BY-SA need attribution if the images are ever shown or redistributed; the manifest has author and licence URL for that.

## How photographs were chosen and vetted
Candidates came from the Commons API (File namespace search, JPEG only, at least 800 px wide, licence filter above, titles screened for drawings, logos, museum pieces). About 16 candidates per label were downloaded at 800 px wide. Each candidate that was kept was opened and looked at, and kept only if the named thing is the main subject and a person would agree with the label at a glance. Rejected: drawings, diagrams, scans of flat covers, crowded shelves or collections, tiny subjects, extreme crops, people-centred pictures. Because the search ranks poorly for plain household nouns, many labels have few keepers; counts were not padded.

## Labels with fewer than five photographs, and why
Commons search ranks plain household nouns poorly (museum pieces, ads, logos, crowded shelves, people photos came first). I kept only photographs that passed a look, and did not pad. A second search pass was made only for milk or juice carton, plastic meat tray, apple core and grass clippings; it added one photograph each for apple core and grass clippings.
- Zero: none.
- One: apple core, grass clippings, milk or juice carton (only a clean single carton), plastic meat tray (the only usable image; real supermarket foam meat trays were not found as clean single-subject photos).
- Two: ceramic plate, chicken bones, coffee grounds, eggshells, glass jar, mobile phone, newspaper, plastic milk bottle, wine bottle, yoghurt pot.
- Three or four: see counts above.
- Weak-fit notes: "chicken bones" images are fried-chicken remains (not raw bones); "coffee grounds" includes grounds in a mug and in a filter paper; "pair of shoes" includes sneakers and sandals; "cutlery" includes disposable plastic and wooden sets; "plastic bag" images are plain bags on a surface; "cling film" images are wrapped food; "t-shirt" includes printed and folded shirts; "envelope" images carry printed letterheads; "coat hanger" includes padded decorative hangers; "aluminium foil" includes small samples. The nappies are unused/unsoiled.
- Labels where no suitable licence-clean photograph was found: none at zero, but apple core, grass clippings, milk or juice carton and plastic meat tray should be treated as unmeasurable (n of 1).

## Limits of the set
- Commons photographs are cleaner, better lit and more deliberate than a phone frame over a bin in a dim kitchen; expect accuracy here to be higher than in real use.
- Many items are branded, overseas packaging (US, EU, HK); few NZ-specific items.
- Several labels have only a handful of images, so per-label accuracy is noisy. Treat results as a rough ordering, not a precise rate.
- Near-duplicates were avoided but some labels have two angles of one object.
- Labels are one per image; many images contain other objects (a mug beside a carton, hands holding items).
- TrashNet classes are materials on plain backgrounds; it is a different task from item naming.

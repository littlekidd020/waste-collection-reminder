# Brief: a test set of real photographs for Sort

The Sort tab of Bin Day NZ names a household thing from a camera frame. To measure how often it is right, we need real photographs (not generated pictures) of household things, each labelled with what it shows. Your job is to assemble that set. The photographs are for measuring only: nothing is trained on them and none of them ships in the app.

The owner has agreed to these downloads, into the scratch folder only: TrashNet from Hugging Face, and a few hundred freely licensed photographs from Wikimedia Commons (about 150 MB in all). Download nothing else.

`<scratch>` is `/private/tmp/claude-501/-Users-kexinli-My-Drive-AI-Projects-waste-collection-reminder/521332a0-11cb-4a15-bb98-7a413713c2c4/scratchpad`. Work only inside `<scratch>/lens/testset/`. Keep your scripts in `<scratch>/lens/testset/tools/`, apart from anything downloaded.

## Part 1: item-level photographs from Wikimedia Commons
For each label below, collect six to eight photographs in which that thing is clearly the main subject, as someone might hold it over a bin: one thing or one small group of the same thing, reasonably close, a real photograph.

Labels: glass jar; glass bottle; wine bottle; drinking glass; ceramic mug; ceramic plate; light bulb; plastic drink bottle; plastic milk bottle; shampoo bottle; spray bottle with trigger; yoghurt pot; ice cream tub; plastic meat tray; plastic bag; cling film; chip packet; bubble wrap; polystyrene foam packaging; takeaway coffee cup; milk or juice carton; aluminium drink can; steel food tin; aerosol can; aluminium foil; newspaper; magazine; envelope; cardboard box; pizza box; egg carton; paper towel roll; till receipt; banana skin; apple core; eggshells; coffee grounds; tea bag; bread; chicken bones; grass clippings; fallen leaves; AA batteries; button cell battery; mobile phone; charging cable; disposable vape; paint tin; gas canister; medicine blister pack; disposable nappy; t-shirt; pair of shoes; plastic toy; frying pan; cutlery; toothpaste tube; toothbrush; coat hanger; compact disc.

How:
- Use the Commons API (`https://commons.wikimedia.org/w/api.php`): search the File namespace, ask for `imageinfo` with `url`, `mime`, `size` and `extmetadata`, and download a scaled copy about 800 px on the long side (`iiurlwidth`). Send a plain client name such as `LensTestSet/0.1` as the User-Agent, with no personal details. Keep to a gentle pace, one request at a time.
- **Licence:** keep only files whose licence is public domain, CC0, CC BY or CC BY-SA. Record it for every file.
- **Vet every photograph by looking at it.** Keep it only if the thing named is the main subject and a person would agree with the label at a glance. Reject drawings, diagrams, logos, museum pieces unlike the everyday thing, crowded scenes, and pictures where the thing is tiny. When a label is hard to fill honestly, keep fewer and say so; do not pad with weak matches.
- Save to `<scratch>/lens/testset/commons/<label>/<nn>.jpg`, with folder names exactly as the labels above.
- Write `<scratch>/lens/testset/commons/manifest.csv`: local path, label, Commons file page URL, author, licence, licence URL.

## Part 2: TrashNet
Download the resized TrashNet archive (about 43 MB) from the Hugging Face dataset `garythung/trashnet`. Unpack it in its own new, empty folder, `<scratch>/lens/testset/trashnet/`. Confirm its licence from the dataset page and note it. Its six classes are materials, not things; that is expected.

## Part 3: README
`<scratch>/lens/testset/README.md`: what is in each folder, counts per label, the licences, how the photographs were chosen and vetted, labels you could not fill, and the limits of the set (Commons photographs tend to be clean, well lit and deliberate, unlike a dim kitchen).

## Rules
- Unpack archives only in their own new empty folder. Run any Python that reads downloaded files with `-I`.
- Never run `rm -rf` on a path held in a shell variable.
- No personal details in any request.
- If Commons blocks or throttles you, slow down; if it still fails, report what you got rather than switching to another source.

## Report back (under 250 words)
Counts per part, labels with fewer than five photographs, licences confirmed, anything that failed.

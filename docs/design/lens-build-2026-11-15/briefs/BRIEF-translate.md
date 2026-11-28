# Brief: translate Sort into the app's four other languages

Bin Day NZ ships in English, Simplified Chinese (zh-Hans), te reo Māori (mi), Korean (ko) and Hindi (hi). A new tab, Sort, names the right bin for a household thing. Its English text is final; your job is the other four languages. There are two bodies of text.

`<scratch>` is `/private/tmp/claude-501/-Users-kexinli-My-Drive-AI-Projects-waste-collection-reminder/521332a0-11cb-4a15-bb98-7a413713c2c4/scratchpad`. The repo is `/Users/kexinli/My Drive/AI Projects/waste collection reminder`.

## Before you translate anything
Read how the app already says things, and match it:
- `BinDayNZ/Resources/Localizable.xcstrings` holds every existing string in all five languages. Find the existing translations of the bin names (Rubbish, Recycling, Glass, Food Scraps, Garden Waste, Food and Garden Waste) and of recurring words (council, bin, collection, rinse, lid, drop-off if present, list, camera if present). Use exactly those terms. Write the glossary you extracted to `<scratch>/lens/translations/glossary.md` first, and keep to it.
- Register: plain, short, direct, as a neighbour would say it. No exclamation marks. Match the length of the English closely; many of these sit in tight spaces (a capsule button, a 44 pt headline).
- Keep every format placeholder (`%@`, `%lld`) exactly, and keep numbers and plastic codes (1, 2, 5) as digits.
- Te reo Māori: use macrons correctly. Where you are not confident of a rendering, still give your best one and list it in the review file (below) with the reason.

## Part 1: the catalogue (things, sentences, rules)
The engine keeps its own text. English lives in the `text` table of `Packages/LensCore/Sources/LensCore/Resources/catalog.json` (read the package's `NOTES.md` for the exact shape). **Do not edit that file.** Write your translations to `<scratch>/lens/translations/catalog-text.json` as `{ "<text key>": { "zh-Hans": "…", "mi": "…", "ko": "…", "hi": "…" } }`, one entry for every key in the table. The package's owner merges it.
- Thing names are the everyday name a shopper would use ("Glass jar", "Takeaway coffee cup").
- Sentences state official rules. Translate the meaning exactly; do not soften, strengthen or add advice. "Lids stay out of recycling" must not become "throw lids away".
- Source titles (names of official documents and organisations): translate descriptive titles, keep proper names of organisations and schemes in English.

## Part 2: the interface strings
`<scratch>/lens/strings-ui.en.json` lists every new interface string with a comment saying where it appears. Write `<scratch>/lens/translations/strings-ui.json` in the format `scripts/add-strings.py` expects (`{"English key": {"zh-Hans": "…", "mi": "…", "ko": "…", "hi": "…", "comment": "…"}}`), then from the repo root run:
```
python3 scripts/add-strings.py <scratch>/lens/translations/strings-ui.json
python3 scripts/check-localizations.py
```
The second must print PASS. If it reports keys missing from your file (strings the builder used in code but did not list), add them and run both again. Never edit `Localizable.xcstrings` by hand and never re-sort it; `add-strings.py` is the only way in.

## Part 3: the review file
`<scratch>/lens/translations/REVIEW.md`: for each language, the renderings you are least sure of (the English, your translation, why), and any English string that was ambiguous. Be specific; a fluent speaker will use this list.

## Rules
- Edit nothing in the repo except through `scripts/add-strings.py`. Do not commit.
- Do not translate by machine-service call; translate yourself.

## Report back (under 250 words)
Counts translated in each part, the check script's last line, and the three renderings per language you would most want a fluent speaker to look at.

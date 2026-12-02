# Auckland data import (waiting for council's data)

Auckland Council publishes no collection-day data, so the app has none for Auckland. [council-data-request.md](council-data-request.md) asks council for it. When council sends a file, `scripts/build-collection-areas.py --auckland` turns it into the same kind of area file the app already uses for the other councils ([collection-area-data.md](collection-area-data.md)).

This was built and tested on 29 November 2026 with made-up data only. No file from council has been through it. Council's field names and values are not known, so nothing about them is built in: a config file names the fields and says what each value means.

## What the file has to say

Council's 2025–26 calendar says rubbish and food scraps are collected weekly, recycling fortnightly in "Week 1" or "Week 2", all on the same weekday. So for each area or property the data needs three things: the weekday, the recycling week, and which bins the property gets.

Two things are not in any file and must come from council in writing:

- **The Monday of a Week 1.** The build never guesses which weeks are Week 1. It refuses to run without `week1Monday`.
- **The reuse terms.** The build refuses to run without a licence name and link.

## The two kinds of file

The config's `kind` chooses one.

### `areas`: a map of collection areas

- A GeoJSON file, or a zipped shapefile (the `.shp`, `.dbf` and `.prj` in one `.zip`). A file geodatabase has to be converted first.
- Coordinates in WGS84 or NZTM2000. The build reads which from the `.prj`, the GeoJSON `crs`, or `areas.crs` in the config. With none of those it tells them apart by size. Any shape that lands outside the Auckland region stops the build, which catches a wrong projection.
- One area per shape. If the file has one shape per property, set `areas.dissolve` to `true`: properties with the same days are merged into blocks, as for New Plymouth.
- An area whose day maps to `null` stays in the file with no dates, so a location in it gets nothing instead of a neighbour's days.

### `properties`: a row per property

- A CSV, such as an export of the lists behind council's collection-day search. Save Excel files as "CSV UTF-8".
- Each row's address is looked up in an address-point CSV: LINZ's NZ Addresses, exported as CSV with its `full_address`, `full_road_name`, `gd2000_xcoord` and `gd2000_ycoord` columns. Downloading it needs a LINZ Data Service account. Check the column names in the export; the config can name others. The layer is CC BY 4.0, so the app's Acknowledgements must credit LINZ as well as council if this route is used.
- The lookup ignores case, macrons, road-type abbreviations ("Rd"), postcodes, the city, and "Mt" or "St" in a suburb. A unit takes its own point or its building's. An address that exists in two suburbs must name its suburb.
- If the rows carry their own coordinates, name those fields (`fields.lon` and `fields.lat`, or `fields.easting` and `fields.northing` for NZTM) and no address points are needed.
- The properties become stretches of road. The app matches an address's street name to them, as it does for Gisborne. A road has one record for each set of days on it. Properties more than `maxGapMetres` apart are never joined, so two streets with the same name in different suburbs stay separate. Every property ends up within `simplifyMetres` of its own stretch, or the build stops.
- Rows that can't be placed are written to `auckland-unmatched.csv` beside the config. The build stops if fewer than `minimumMatched` of the rows are placed (95% unless the config says otherwise).

## The config file

Keep the config and council's files in a folder outside `BinDayNZ/Resources`. Everything in that folder ships in the app, and the build refuses to read from it.

Every value in these two examples is made up.

```json
{
  "notes": "Example only. Every value here is made up.",
  "kind": "areas",
  "datasets": ["Rubbish and recycling collection days"],
  "url": "https://www.aucklandcouncil.govt.nz/rubbish-recycling",
  "licence": {"name": "CC BY 4.0", "url": "https://creativecommons.org/licenses/by/4.0/"},
  "retrieved": "2027-01-20",
  "validUntil": "2027-06-30",
  "week1Monday": "2027-02-01",
  "areas": {"path": "Collection_Days.zip"},
  "fields": {"day": "COLLECTION_DAY", "week": "RECYCLING_WEEK", "foodScraps": "FOOD_SCRAPS"},
  "values": {
    "day": {"Monday": "monday", "Tuesday": "tuesday", "Wednesday": "wednesday", "Thursday": "thursday", "Friday": "friday",
            "No kerbside collection": null},
    "week": {"Week 1": 1, "Week 2": 2},
    "foodScraps": {"Yes": true, "No": false}
  },
  "points": [
    {"lon": 174.7609, "lat": -36.88, "from": "2027-01-20",
     "expect": {"rubbish": ["weekly", "2027-01-26"], "recycling": ["fortnightly", "2027-02-09"]}}
  ]
}
```

```json
{
  "notes": "Example only. Every value here is made up.",
  "kind": "properties",
  "datasets": ["Collection day lists"],
  "url": "https://www.aucklandcouncil.govt.nz/rubbish-recycling",
  "licence": {"name": "CC BY 4.0", "url": "https://creativecommons.org/licenses/by/4.0/"},
  "retrieved": "2027-01-20",
  "validUntil": "2027-06-30",
  "week1Monday": "2027-02-01",
  "properties": {
    "path": "collection-day-lists.csv",
    "addresses": {"path": "nz-addresses.csv", "where": {"territorial_authority": "Auckland"}},
    "minimumMatched": 0.95,
    "maxGapMetres": 200,
    "simplifyMetres": 5
  },
  "fields": {"address": "Address", "day": "Collection day", "week": "Recycling week"},
  "defaults": {"foodScraps": false},
  "values": {
    "day": {"Mon": "monday", "Tue": "tuesday", "Wed": "wednesday", "Thu": "thursday", "Fri": "friday", "": null},
    "week": {"1": 1, "2": 2, "Weekly": "weekly", "": null}
  },
  "points": [
    {"lon": 174.7609, "lat": -36.88, "address": "14 Valley Road, Mount Eden, Auckland 1024", "from": "2027-01-20",
     "expect": {"rubbish": ["weekly", "2027-01-26"], "recycling": ["fortnightly", "2027-02-09"]}}
  ]
}
```

| Key | Needed | What it is |
| --- | --- | --- |
| `kind` | Yes | `"areas"` or `"properties"` |
| `datasets`, `url` | Yes | Council's names for the data and a web page for it. The Acknowledgements page shows both. |
| `licence.name`, `licence.url` | Yes | The reuse terms council stated |
| `retrieved` | Yes | The day council supplied the file. The app offers nothing from data more than 400 days old. |
| `validUntil` | Yes | The last day the data and the Week 1 and 2 calendar are good for |
| `week1Monday` | Yes, when any week maps to 1 or 2 | The Monday of any Week 1, from council. Must be a Monday. |
| `fields.day` | Yes | The field holding the collection weekday |
| `fields.week` | Yes, unless `defaults.recycling` is `false` | The field holding the recycling week |
| `fields.foodScraps` | Or `defaults.foodScraps` | The field saying whether the property has a food scraps bin |
| `fields.rubbish`, `fields.recycling` | No | Fields saying whether the property gets that bin. Without them every property with a day does. |
| `fields.address`, `fields.suburb` | `address` for properties | The address field, or a list of fields joined with spaces. `suburb` names a separate suburb field. |
| `fields.lon` and `lat`, or `easting` and `northing` | No | The rows' own coordinates, in place of address points |
| `values.day` | Yes | Each value of the day field, mapped to a weekday name, or to `null` for no collection |
| `values.week` | With `fields.week` | Each value mapped to `1`, `2`, `"weekly"`, or `null` (recycling left to the person) |
| `values.foodScraps` and the like | With the field | Each value mapped to `true` or `false` |
| `defaults` | See above | `rubbish`, `recycling` or `foodScraps` set to `true` or `false` for every property, when the data has no field for it |
| `areas.path`, `areas.crs`, `areas.dissolve` | `path` | The file, relative to the config. `crs` overrides the coordinate system. |
| `properties.path`, `properties.encoding` | `path` | The CSV. The encoding is UTF-8 unless stated (`cp1252` for Excel's plain CSV). |
| `properties.addresses` | Unless the rows have coordinates | `path`, and optionally `fields` (the `address`, `road`, `lon` and `lat` column names), `where` (columns and the text they must hold) and `encoding` |
| `properties.minimumMatched`, `maxGapMetres`, `simplifyMetres` | No | 0.95, 200 and 5 unless stated |
| `points` | No | Properties checked by hand: `lon`, `lat`, `from` (the day of the check) and `expect` (each bin's frequency and next date). For properties, also `address` as the app writes it. |
| `notes` | No | Anything. The build ignores it. |

Values are matched without regard to case or surrounding spaces. A number such as `1.0` is read as `1`. An empty value is the key `""`.

## Running it

```bash
scripts/build-collection-areas.py --auckland ~/auckland-council-data/config.json
```

Nothing is downloaded, and no other council's file is touched. It writes:

- `BinDayNZ/Resources/CollectionAreas/collection-areas-auckland-council.json`;
- Auckland Council's entry in `collection-area-sources.json`, leaving the other entries as they are;
- `auckland-import-report.json` beside the config, and for properties `auckland-unmatched.csv`.

To try a config without touching the app's resources, add `--out` with a scratch folder. `--today` sets the build date, as for the other councils.

The tests run on made-up data and need no network:

```bash
python3 -m unittest discover -s scripts/tests -v
```

## What stops the build

- The config leaves out a required key, has a key the script doesn't know, or gives a `week1Monday` that isn't a Monday.
- A value in the data that `values` doesn't explain, or a field the data doesn't have. Ask council what a new value means before adding it.
- `validUntil` has passed, `retrieved` is in the future, or the file is 400 days old or more.
- A shape outside the Auckland region, a projection other than NZTM2000 or WGS84, a shapefile that isn't polygons, or one without its `.dbf`.
- Too few rows placed on the map, a CSV missing a column the config names, or a CSV in the wrong encoding.
- A property that ends up further from its own stretch of road than `simplifyMetres`.
- A checked property in `points` that comes out differently from what council's page said.
- Nothing in the file getting any dates.

A stopped build writes no area file and leaves the manifest alone.

## After a successful import

1. Read the printed summary. It counts areas or rows for each combination of day, week and bins. Check that the split looks like a real city.
2. Look up about 20 addresses on council's page by hand, spread across days and weeks, and add them to `points`. The build then checks them every time.
3. Run `xcodegen generate` so the new file is in the app.
4. Update the Swift tests that list the bundled data: `bundledCouncils`, and the publishers and licences in `testAcknowledgementsCreditEveryBundledSource` (`BinDayNZTests/AddressScheduleServiceTests.swift`).
5. Check the wording. The editor's note says the dates came from "Auckland Council open data". If council supplies the data under other terms, that line, the Acknowledgements text and the privacy text need to say so. If LINZ address points were used, credit LINZ.
6. Try an Auckland address in the simulator.

How the app behaves once the file is bundled, with no app change:

- **The draft comes first.** For an Auckland address in the data, the dates appear under the address and "Review bin schedule" is the main button. "Get dates from Auckland Council" stays as the second button. For an address the data doesn't cover, the council page is still the main button.
- **Public holidays are not in the file.** The draft shows regular dates. The app's own holiday list then offers council's rule (one day later for the rest of that week) as a one-tap change on the Today screen, the same as for a schedule entered by hand.
- **`validUntil` ends the drafts.** The app offers no draft after that day. It also hides the whole draft when any bin's next date falls after it, so with fortnightly recycling the drafts can stop up to two weeks before that day. Set it to the real last day council's data and calendar cover.
- **A full build keeps Auckland's credit.** `scripts/build-collection-areas.py` without `--auckland` rebuilds the other councils and keeps Auckland's manifest entry. It stops if Auckland's `validUntil` has passed.

## What is still unknown

- **Council's schema.** Which fields and values it uses, whether it sends areas or lists, and whether rubbish, recycling and food scraps come in one layer or one each. The import reads one layer.
- **Services that differ.** The Hauraki Gulf islands, rural areas and the city centre may not follow the calendar. Their values would need mapping, possibly to `null`.
- **The shapefile reader on a real file.** It was written from the format's description, and the tests read shapefiles the tests wrote. The first real file is its first real check.
- **The size of a road file.** On made-up streets the road form comes to about 15 bytes per address. At 600,000 addresses that would be about 9 MB, against 1.7 MB for the thirteen councils bundled today. An area map would be far smaller. If council sends lists, decide then whether to ship that size, or to add a compact form to the app.
- **Road names that differ between LINZ and Apple Maps.** The app's road key spells out the road type and a direction, but not "St" for "Saint" or "Mt" for "Mount". An address on such a road may get no draft. It would get no wrong one.

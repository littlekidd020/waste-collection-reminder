# Collection-area data

Bin Day NZ suggests a collection schedule from an address when the address's council publishes its kerbside collection areas, each property's collection day or each road's collection day as open data. This note covers where the data comes from, how it becomes a schedule, how it was checked, and how to refresh it.

## What the person sees

1. They choose an address in setup or in Change schedule. Apple Maps gives its map location.
2. If the council has bundled areas, `AddressScheduleService` finds the area that contains the location, on the phone, and drafts each bin's frequency and next collection date. Where the council gives a day for each road (Gisborne), it looks for the address's own street near the location instead.
3. The dates appear under the address with a line saying where they came from. "Review bin schedule" opens the editor with the same note at the top. The person still confirms the dates before Continue or Save is enabled.
4. If the location is within 30 m of an area with different days, or just outside every area, the note turns amber. It tells the person to check with the council, because the property may belong to the area next door. On a road whose day changes partway along, the same happens near the change.

Nothing about the address leaves the phone for this. Councils without open data are unchanged: the person enters dates by hand, and in Auckland they can also use the council's page in the app.

## Rules the app follows

- A schedule the person has confirmed is never replaced. An unconfirmed one follows the address. A draft from an earlier address is cleared (setup) or replaced by the saved schedule again (Change schedule) when the new address has no published dates.
- Change schedule never offers a draft for the saved address itself. The saved schedule stays as it is.
- A bin is left out when two layers disagree about it. Inorganic is never drafted.
- Data more than 400 days old is not offered (`AddressScheduleService.maximumDataAgeInDays`). Refresh it before each release.
- Where a council names its weeks without dates ("Week 1", a red week, a Blue sticker), the dates come from its printed calendar. The file records the calendar's last day (`validUntil`), and no dates are offered after it.
- Holiday changes are not in the data. The person adds them in the editor, as before.

## Sources

The datasets are CC BY 4.0, except the Wairarapa layer, which is CC BY 3.0 NZ. The Acknowledgements page (Settings) credits each source, links the dataset and licence, and says the boundaries and road lines were simplified and the dates worked out by the app.

| Council | Dataset | Service | What it gives |
| --- | --- | --- | --- |
| Christchurch City Council | Refuse, Recycling and Organic Collection (OpenData) | `gis.ccc.govt.nz/.../OpenData/SiteUtility/FeatureServer/13`, `/12`, `/8` | Day, Frequency and WeekNumber per area, one layer per bin |
| Palmerston North City Council | PNCC Refuse Collection | `geosite.pncc.govt.nz/.../Public/WEB_Refuse/MapServer/0` | Bag day, recycling day, which week is bin and which is crate |
| Marlborough District Council | Recycling/Waste Collection Day | `gis.marlborough.govt.nz/.../OpenData/OpenData3/MapServer/3` | Collection day and the next waste and recycling dates, refreshed daily |
| Taupō District Council | Refuse Collection | `services7.arcgis.com/S7DHOirgbYgdtrbR/.../Refuse_Collection/FeatureServer/0` | Collection day per zone |
| Waimakariri District Council | Kerbside Collection Areas | `gisservices.waimakariri.govt.nz/.../KerbsideCollection/MapServer/2` | Collection day and Week 1 or 2 per area |
| Invercargill City, Southland District and Gore District Councils | Southland Refuse Collection Days, published by Environment Southland | `services3.arcgis.com/v5RzLI7nHYeFImL4/.../SouthlandRefuseCollectionDays/FeatureServer/0` | Council, collection day and Week 1 or 2 per area |
| Masterton, Carterton and South Wairarapa District Councils | Masterton Rubbish Collection Zones (CC BY 3.0 NZ) | `gis.mstn.govt.nz/.../RubbishCollectionZones/MapServer/0` | Council, rubbish day, and the sticker week of the wheelie bin and the glass crate |
| New Plymouth District Council | NPDC Cadastral: Rated Refuse Properties | `services2.arcgis.com/JthOmqz8HxPqljUO/.../OpenData_Cadastral/FeatureServer/2` | Collection day and Blue or Yellow week for each property that pays for collection |
| Gisborne District Council | Refuse and Recycling Collection Day | `services7.arcgis.com/8G10QCd84QpdcTJ9/.../refuse_recycling/FeatureServer/1` | Collection area and day for each road, as lines along the roads |

The Southland layer's licence asks users to credit the three source councils, so each of them is credited as the publisher of its own areas. The Wairarapa layer sits on Masterton District Council's map server, so Masterton District Council is credited for all three councils' areas, once.

The build only reads these published open data services. It never queries a council's website or address search.

## How a schedule is worked out

Where a council names its weeks, the build pins each named week to one of two fortnights: **A**, the week of Monday 5 January 2026 and every second week after it (around now: 23 November, 7 and 21 December 2026, 4 January 2027), and **B**, the weeks in between (30 November, 14 and 28 December 2026). The mapping was read from the council's calendars.

- **Christchurch:** red (rubbish) and yellow (recycling) bins alternate weeks, and green (organics) is weekly. The fortnight phase comes from the layers' `ValidFrom` dates. That is each area's first collection, which agrees with the phase for 155 of 155 refuse areas and 156 of 156 recycling areas. The build stops if agreement falls below 90%. Weeks are counted in pairs from Monday 29 December 2025. "Week One" recycling and "Week Two" rubbish fall in the first week of each pair, and "Week Two" recycling and "Week One" rubbish in the second.
- **Palmerston North:** bags weekly. Recycling alternates between the wheelie bin and the glass crate on the recycling day. The council refreshes `CollDescr` ("Bin next week / Crate week after that") with `CollectionDate`, so the week after `CollectionDate` fixes the fortnight. The build stops if `CollectionDate` is more than a week from the build date. Inner-city "Bin and Crate every week" areas get both weekly. Areas outside the collection area get nothing.
- **Marlborough:** waste and recycling (with the glass crate) alternate weeks on the collection day. The next dates come straight from the data. The build stops if the two dates are not seven days apart on that day.
- **Taupō:** rubbish (bags with a pre-paid sticker), recycling and glass go out weekly in urban areas, so only the day comes from the data. Zones collected twice a week ("Tuesday & Friday") are left to the person.
- **Waimakariri:** organics weekly; the recycling and rubbish bins alternate. The 2026 calendar puts Week 1 recycling in A and Week 1 rubbish in B, and Week 2 the other way round. Days such as "Friday Small Lane" and "Wednesday Early Collection" count as that weekday. "Limited Services apply" areas (Ohoka, Southbrook) are left to the person. Organics and rubbish bins are optional, so a person without one removes it from the draft. Calendar checked until 31 December 2026.
- **Invercargill:** rubbish weekly; the yellow recycling bin in B for Week 1 and A for Week 2. "CBD" areas are left to the person. Calendars checked until 31 December 2027.
- **Southland District:** recycling and rubbish alternate; Week 1 has recycling in B and rubbish in A, Week 2 the other way round. Calendars checked until 31 December 2027.
- **Gore:** recycling and rubbish alternate. Gore's calendar goes by day, not week number: Monday and Tuesday areas have recycling in A and rubbish in B, Wednesday and Thursday areas the other way round. The data marks those Week 1 and Week 2; the build stops if that pairing changes. Calendars checked until 31 December 2027.
- **Masterton, Carterton and South Wairarapa:** rubbish bags weekly, and everything goes out on the rubbish day. The councils' shared 2026/27 calendar has red weeks (B) and blue weeks (A). Sticker 1 puts the recycling wheelie bin out in red weeks and the glass crate in blue weeks; sticker 2 the other way round. South Wairarapa's calendar has every wheelie bin in red weeks, and the build stops if one of its zones says otherwise. Calendar checked until 31 March 2027.
- **New Plymouth:** the food scraps bin weekly. Yellow properties have recycling in A and glass and landfill rubbish together in B; Blue properties the other way round (2026/27 calendars, October 2026 to September 2027). The layer has one shape per property, so the build merges properties with the same rules into blocks, and the file holds no property boundaries. The build stops if any property's `NewCollect` day differs from its collection day (a route change is coming).
- **Gisborne:** rubbish and recycling go out weekly on the collection day, so only the day comes from the data. The layer has six collection areas (City Centre and Te Hapara on Wednesday, Inner Kaiti and Whataupoko on Tuesday, Mangapapa and Lytton West on Thursday, Outer Kaiti, Wainui and Makorori on Monday, the Poverty Bay Flats on Friday, Ruatoria Township on Wednesday), each a set of roads. The build stops if an area or a day appears that isn't on that list. 19 of the 493 roads change day partway along (Gladstone Road, for one), so the file has 512 stretches of road, each with its own day.

Areas whose data does not fit these rules are left to the person: depots and collection points, "Not Collected", inner-city "Daily", "outside collection area", twice-weekly zones, "Limited Services", Invercargill's "CBD" areas, properties without a week or day, and rows that disagree with the description. They stay in the files with no dates, so a location inside one gets no dates from that layer instead of borrowing the dates of the area next door, and a location near one is marked uncertain. The build prints how many there are. On 28 November 2026: 7, 3 and 3 Christchurch areas (refuse, recycling, organics), 6 in Palmerston North, 3 in Marlborough, 4 in Taupō, 2 in Waimakariri, 5 in Invercargill, 1 in Southland District (Te Anau, below) and 1 New Plymouth group of 44 properties.

Marlborough's and Invercargill's areas are drawn block by block, with gaps for the roads, and so are New Plymouth's merged blocks. A map location that lands on a road takes the nearest block within 30 m and is marked uncertain, so the person is asked to check it with the council. Apple Maps address points normally sit on the property, inside the block (see Checks).

Where a council gives a day for each road, the address's text matters as well as its map location. The app takes the street from the address's first part, after the house number ("Hinaki St" from "40 Hinaki St, Inner Kaiti, Gisborne"), and looks for a road of that name within 150 m of the location (`AddressScheduleService.roadReach`). Names are compared without case, accents or punctuation, with the road type written out ("Rd" and "ROAD" agree) and a direction after it ("Gladstone Rd S" and "GLADSTONE ROAD SOUTH"). The nearest stretch of that road gives the days. A nearer road of another name doesn't count, so a corner property goes by the street it is addressed to. The draft is marked uncertain when a stretch of the same road with other days is no more than 30 m further away than the nearest one. With no street in the address, or no road of that name nearby, there is no draft: the app never falls back on the nearest road's days.

## Checks

- **Christchurch:** on 28 November 2026 a Week Two, Friday property was looked up by hand on the council's own collection-day page. It showed recycling next on Friday 11 December 2026 and organics on Friday 4 December. The build repeats that check from the data and stops if it differs. `AddressScheduleServiceTests` checks the same point through the app's own code.
- **Marlborough address points:** on 28 November 2026, 13 Blenheim street addresses were looked up with Apple Maps, as the app does, and matched against the data. All 13 landed inside a block with dates, none on a road. 3 were marked uncertain, because the block across the street collects on other days. The council's office (15 Seymour Street) and a Picton town-centre address fall in "Daily" areas and get no dates. A rural Woodbourne address was outside every area. In the simulator, 30 Redwood Street drafted rubbish for Thursday 3 December and recycling and glass for Thursday 10 December. These Marlborough dates come only from the data and have not been checked with the council.
- **Invercargill:** the council's address search returned nothing in a browser on 28 November 2026, so no property was looked up. Its bin-collections page puts Bluff on Wednesday, Week Two, and all 60 Bluff areas in the data are Wednesday, Week 2. The Week Two calendar gives recycling on Wednesday 9 December 2026; the build checks a Bluff address (12 Gore Street) against that.
- **Southland District:** the council's calendars list each town's day and week. Of 10 towns compared with the data, 9 agree (Winton, Manapouri, Lumsden, Otautau, Tuatapere, Riverton South, Wyndham, Edendale and Balfour); a wider pass over the calendar's town list found no other disagreement, apart from place names Apple Maps put in the wrong town. **Te Anau** disagrees: the data says Monday, Week 2, and the 2026 and 2027 calendars say Monday, Week One. The build keeps Te Anau's area with no dates and stops if the data there changes, so a person can look again. It checks Winton (Monday, Week Two in the calendar) on every build.
- **Gore:** the data's Monday and Tuesday areas are Week 1 and its Wednesday and Thursday areas Week 2, as the calendar's two phases require. No property was looked up.
- **Masterton, Carterton and South Wairarapa:** the three calendars share the red and blue weeks. South Wairarapa's zones are all sticker 1, as its calendar says. No property was looked up.
- **Taupō and Waimakariri:** only the days come from the data (Taupō) or the day and week label (Waimakariri, with the phase from its calendar). No property was looked up.
- **New Plymouth merging:** about 2,000 properties per group were sampled. At least 99.7% of each group's sample lands inside its own merged area. 128 sampled properties also lie in another group's area, because the council maps an overlapping property there with another sticker or day; the app calls such locations uncertain. 3 sampled properties land in another area by mistake. The build stops if fewer than 99% land inside their own area or more than 1% land wrongly elsewhere. No property was looked up.
- **Gisborne:** the council's own Refuse & Recycling map shows this layer, so its days are the ones residents are given, although the layer was last edited in 2019. On 29 November 2026, 55 addresses across the district were looked up with Apple Maps, as the app does, and 50 came back. 48 of them got a draft from their own street, 1 m to 78 m from the map location, none uncertain. The other two, in Tolaga Bay and Te Karaka, are outside the layer's collection areas and get no dates (the roads of the same name in the data are 40 km and 23 km away, in Gisborne). A spot by the corner of De Lautour Road (Tuesday) and Hudson Street (Monday) gets Tuesday for a De Lautour Road address and Monday for a Hudson Street one. In the simulator, Apple's suggestions offered no result for "40 Hinaki St Gisborne" but did offer the street; choosing "Hinaki St, Inner Kaiti, Gisborne" in Change schedule switched the council to Gisborne and drafted rubbish and recycling for Tuesday 1 December 2026. No property was looked up on the council's site.
- **Geometry:** boundaries and road lines are simplified to within 2 m and stored in units of 1e-5 degrees, about a metre. Testing 1,500 sample points per Christchurch layer against the original and the simplified shapes put 16 (refuse), 3 (recycling) and 8 (organics) in a different area, all within 1 m of an edge. That is well inside the 30 m uncertainty margin.
- **Size:** about 1.7 MB for all thirteen councils (Christchurch 439 KB, Southland District 377 KB, New Plymouth 236 KB, Invercargill 195 KB, Gisborne 169 KB; the rest under 100 KB each).

## Refreshing

```bash
python3 scripts/build-collection-areas.py
```

Run it before each release, read the printed summary, and review the diff. Use `--cache DIR` to keep the downloads between runs. The script writes one `collection-areas-<council id>.json` per council and `collection-area-sources.json` (for Acknowledgements) to `BinDayNZ/Resources/CollectionAreas`. Anchors are written on or after the build date. After adding a council, run `xcodegen generate` so the new file is bundled.

If the script stops with `STOP:`, the council has changed its data, or a calendar the rules were read from has ended. Look at the change, or the council's new calendar, before you adjust the rules or `valid_until`. Waimakariri's calendar runs out first, on 31 December 2026; until its 2027 calendar has been checked, the app offers no Waimakariri dates from 1 January 2027 and the build stops.

## Adding a council

A council can be added when its collection areas (or properties, or roads) are open data under a licence that allows reuse with attribution, and every fortnightly bin's week can be pinned to a date: a reference date, next-collection dates, first-collection dates, or a printed calendar. Check one property by hand against the council's own information where its lookup works, and add it to the council's `points` in the script. The script also handles:

- a layer shared by several councils (`select`);
- the last day of the calendar a fortnight was read from (`valid_until`);
- places where the data contradicts the council's own information (`disagreements`): the area is left to the person, and the build stops when the data there changes;
- property layers (`dissolve`), merged into blocks;
- road layers (`roads`, naming the field that holds the road name): each road's lines are stored under `"roads"` instead of `"areas"`, a record for each stretch with its own days, and the app matches the address's street by name.

Checked on 28 November 2026 and left out:

- **Tararua:** CC BY 4.0, but only rubbish days; recycling and glass alternate in zones the layer doesn't hold.
- **Timaru, Dunedin, Whangārei, Queenstown-Lakes, Kaipara (draft), Hutt City, Western Bay of Plenty:** no licence that allows reuse.
- **Whanganui:** the published endpoint returned 404.

Auckland publishes no collection areas; the request in `docs/council-data-request.md` asks for them.

## Files

- `scripts/build-collection-areas.py`: downloads, rules, checks, merging, simplification, output.
- `BinDayNZ/Resources/CollectionAreas/`: the bundled data.
- `BinDayNZ/Services/AddressScheduleService.swift`: loading, matching and the draft.
- `BinDayNZ/Views/Onboarding/AddressSearchView.swift` and `BinDayNZ/Views/Today/ChangeAddressView.swift`: where drafts are applied.
- `BinDayNZTests/AddressScheduleServiceTests.swift`: geometry, road names, dates, the bundled files, calendar end dates and one check per council.

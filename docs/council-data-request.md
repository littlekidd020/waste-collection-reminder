# Auckland Council data request (sent 5 December 2026)

Drafted 28 November 2026, rewritten 29 November 2026, sent 5 December 2026. Auckland has no published collection-day data. Auckland people enter their days by hand or, since version 2.1, open council's own collection-day page inside the app, which reads the dates shown there. With council's data the app could work out the days on the phone, with no address leaving the device.

## Status

All four routes went out on Saturday 5 December 2026. The two emails are in the Outlook Sent folder.

| Route | Where it went | State on 5 December 2026 |
|---|---|---|
| Formal request (the letter below) | Email to officialinformation@aucklandcouncil.govt.nz | Sent. Decision due Monday 25 January 2027. No acknowledgement or reference number yet. |
| Geospatial team (the short version below) | Council's Contact the Geospatial team form | Submitted. Council's confirmation page says it aims to reply within one business day, and longer for complex requests. |
| Request 747 (the comment below) | data.govt.nz | Posted. It appears once data.govt.nz has moderated it. |
| Ward councillors (the note below) | One email to both of your ward's councillors | Sent. |

## What the app needs

Council's 2025–26 collection calendar says rubbish and food scraps are collected weekly and recycling fortnightly, all on the same weekday, in "Week 1" or "Week 2". (Read through search results, because council's site refuses automated readers.) So the app needs three facts for each property or collection area:

1. the collection weekday;
2. the recycling week, and one date that falls in Week 1;
3. which collections the property gets, where that differs.

## Background

- No open dataset or API for household collection days exists.
- [data.govt.nz request 747](https://data.govt.nz/datasetrequest/show/747) (May 2022): council mentioned two sources, the SharePoint lists that feed its collection-day search and a shapefile of rubbish and recycling collection days. It said the lists aren't linked to its GIS layers, and asked which the requester wanted and what for. The requester never replied. The wording was checked on the page itself on 5 December 2026, before the comment below was posted.
- [data.govt.nz request 304](https://data.govt.nz/datasetrequest/show/304) (2017): council said there was no API and raised capacity concerns.
- Checked on 29 November 2026: there is no collection-day dataset on data.govt.nz, on Koordinates or among Auckland Council's published ArcGIS items, and no released copy on FYI.org.nz. Council's ArcGIS organisation holds only its waste Request for Service layers and maps (contract areas, plus test and demo copies), and their terms limit them to council's Request for Service applications.
- Checked on 5 December 2026: council's public map server (mapspublic.aucklandcouncil.govt.nz, its arcgis, arcgis2 and arcgis3 services) has no waste or collection layer in any public folder. The folders that need a login are OpenData, and on arcgis2 LiveMaps and info.
- Council has run bin-day reminders with a vendor before: a [UbiQuity case study](https://www.ubiquity.co.nz/auckland-council-case-study-bin-day) describes SMS reminders that residents signed up for by texting their address. It doesn't say whether the service still runs.
- Council's website refuses automated requests (its property API answers "Authorisation error. Current IP address logged."), so scraping it is not an option. It refuses Claude's in-app browser too, but opens normally in your own Chrome. Its Geospatial form has an "I'm not a robot" check, and its Request official information form requires a property address, suburb and postcode.
- Council has released map data this way before: the notified Unitary Plan as shapefiles under a Creative Commons licence ([FYI request 1176](https://fyi.org.nz/request/1176-geodata-for-notified-unitary-plan), 2013).
- The likeliest refusal is that each address can already be looked up on council's website (section 17(d) of the Act). The Ombudsman's [guide to that section](https://www.ombudsman.parliament.nz/resources/publicly-available-information-guide-section-18d-oia-and-section-17d-lgoima) says it can't be relied on where the public version is in a different format, and gives the example of a register that could be searched online but was requested as a CSV file (case 413631, 2017).

## How it was sent

Where a text below says [date], the sent copy says 5 December 2026, the day the formal request went.

1. **Formal request.** Sent by email to officialinformation@aucklandcouncil.govt.nz, the address listed under "By email" on council's [Make an official information request](https://www.aucklandcouncil.govt.nz/en/about-auckland-council/privacy-official-information-requests/make-an-official-information-request.html) page and on its Contact us about official information services page. The other route is council's [Request official information form](https://www.aucklandcouncil.govt.nz/en/about-auckland-council/privacy-official-information-requests/make-an-official-information-request/request-official-information.html).
2. **Geospatial team.** Council's route for datasets that aren't on its open data site is the [Contact the Geospatial team](https://www.aucklandcouncil.govt.nz/en/geospatial/geomaps/contact-geospatial.html) form, which takes the short version below.
3. **Request 747.** The comment below answers council's 2022 question on the public record.
4. **Your ward councillors.** Elected members can ask council staff directly, and can push for the data to be published for everyone. The note below went to both of your ward's councillors, whose addresses are on council's ward pages.

## Timing and follow-up

- Council must decide within 20 working days, and 25 December to 15 January don't count. The request reached council on Saturday 5 December 2026, so the count starts on Monday 7 December and the decision is due on Monday 25 January 2027. Council can extend the time when there is a lot to collate or it needs to consult.
- Council's information sheet says it will tell you the cost before it starts collating, and that it publishes some responses on its website with the requester's name withheld.
- Two reminders are set in Claude, for 7 December 2026 (has council acknowledged the request?) and 20 January 2027 (has it answered?). The second runs three working days before the due date, so it can catch an extension notice or an early answer. Each checks the Outlook inbox and drafts the next message. Neither sends anything.
- If council says the information is already public: reply with the Ombudsman's guide above.
- If council says the request needs substantial collation: its information sheet says it will help narrow the request first. Offer to take the lists or the shapefile alone, or ask what the charge would be.
- If council sends files without reuse terms: ask for a licence statement before shipping anything.
- If council refuses, or hasn't answered by its due date: a complaint to the Ombudsman is free.

## Letter

Subject: Official information request: household collection days as data, for a free reminder app

Kia ora,

Under the Local Government Official Information and Meetings Act 1987, I'm asking for the data behind council's "Find your rubbish, recycling and food scraps collection day" search, as electronic files, and for the terms on which I may reuse it.

**The information**

For each household property or collection area in Auckland:

1. the collection weekday;
2. the recycling week (Week 1 or Week 2), and one date that falls in Week 1;
3. which collections it gets (rubbish, recycling, food scraps), where that differs.

In reply to data.govt.nz request 747 (May 2022), council mentioned two sources: the SharePoint lists that feed the collection-day search, and a shapefile of rubbish and recycling collection days. Please send both: an export of the lists with each row's address or coordinates (CSV or Excel is fine), and the shapefile. Please also tell me when each was last updated, what each field and value means, and how council announces changes to collection days. If only one is practical, I'd prefer the lists, since the search uses them.

**Reuse**

Please state in your reply the terms on which the data can be reused inside the app. Creative Commons Attribution 4.0, which council uses for its open data, would suit, and I'm happy to follow other conditions. If council would rather publish the data on its open data site, that would suit just as well.

**Why I'm asking for the files**

Each address can be looked up on council's website, but the search gives one property at a time, so the data isn't publicly available in the form I'm asking for. The Ombudsman's guide to section 17(d) says that section can't be relied on where the public version is in a different format, and gives the example of a register that could be searched online but was requested as a CSV file (case 413631).

**What it's for**

Request 747 asked what the data is for. I make Bin Day NZ, a free iPhone app that reminds people the night before their bins go out, in English, te reo Māori, Chinese, Korean and Hindi. It has no ads, no accounts and no tracking, and keeps everything on the phone. It suggests a household's collection days from its address for 13 councils whose collection areas or days are open data, among them Christchurch, Palmerston North, New Plymouth and Gisborne. The days are worked out on the phone from data shipped inside the app. In Auckland, people enter their days by hand, or open council's collection-day page inside the app and choose their property there.

With council's data the app would do the same for Auckland:

- No address would leave the phone, and the app would make no requests to council's systems, so it adds no load to them.
- People check the suggested days before saving them.
- Each copy of the data carries an expiry date. After it the app stops suggesting days from that copy, so an old copy can't mislead anyone.
- I'd credit council in the app, and update or remove the data whenever council asks.

Please tell me the format and any charge before you start. If part of this is quicker to release than the rest, I'd welcome that part first.

Ngā mihi,
[Your name]
Bin Day NZ: https://apps.apple.com/app/id6761326182

## Short version for the Geospatial team form

Kia ora. I'd like to request a dataset that isn't on Auckland Council Open Data: household rubbish, recycling and food scraps collection days. For each collection area or property I need the weekday, the recycling week (Week 1 or Week 2) and which collections it gets. Council mentioned a shapefile of collection days in reply to data.govt.nz request 747 (May 2022). It's for Bin Day NZ, a free reminder app that works out collection days on the phone, so it would make no requests to council's systems. Council has run bin-day SMS reminders with a vendor before; with this data the app would give iPhone users the same reminders, in five languages, at no cost to council. I also sent a formal request to the official information team on [date]. Could you tell me who looks after this layer, and whether it could be released or published under CC BY 4.0?

## Note for your ward councillors

Subject: Publishing Auckland's bin collection days as open data

Kia ora [councillors' names],

I live in [your ward] and I make Bin Day NZ, a free iPhone app that reminds people the night before their bins go out. It has no ads, no accounts and no tracking. For 13 councils that publish their collection days as open data, among them Christchurch and Palmerston North, the app suggests a household's days from its address, worked out on the phone.

Auckland Council doesn't publish this data, although in 2022 it mentioned holding a shapefile of collection days (data.govt.nz request 747). I asked council for it under the Local Government Official Information and Meetings Act on [date].

Would you support council publishing household collection days as open data under CC BY 4.0, like its other open data? Any app could then remind Aucklanders of their bin day, at no cost to council, and fewer bins would be missed.

Ngā mihi,
[Your name]

## Comment for request 747

To answer council's question from May 2022: both would help, the SharePoint lists behind the collection-day search and the shapefile. I'd use them in Bin Day NZ, a free bin reminder app that works out collection days on the phone, so it would make no requests to council's systems. I asked council for them under LGOIMA on [date]. Publishing them on council's open data site under CC BY 4.0, as Christchurch and Palmerston North do with theirs, would let anyone reuse them.

## Questions for council once it replies

The letter keeps the request short. These can wait until council says what it holds:

- Which Monday starts a Week 1, and does the Week 1 and Week 2 pattern run unbroken across the year end?
- Is there one layer or list for all three bins, or one each?
- What coordinate system is the shapefile in? Do the lists' rows carry coordinates or a LINZ address ID? Either would make the match to the map exact.
- Until what date are the data and the calendar good?
- How are the Hauraki Gulf islands, the city centre and rural areas shown where they don't follow the calendar?

## When the data arrives

- The import is built and tested on made-up data: `scripts/build-collection-areas.py --auckland CONFIG.json`. The config, the steps and what stops the build are in [auckland-data-import.md](auckland-data-import.md).
- Keep council's files outside the app's resources folder. The build refuses to read them from there.
- An area map gives a small file. Lists give a road file of about 9 MB for 600,000 addresses, against 1.7 MB for the thirteen councils bundled today. If council sends only lists, decide then whether to ship that size or build areas from the points.
- Before shipping, look up about 20 addresses on council's page by hand and add them to the config's `points`, so the build checks them every time.

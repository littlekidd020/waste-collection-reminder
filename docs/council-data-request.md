# Auckland Council data request (draft, not sent)

Drafted 28 November 2026, updated 29 November 2026. Bin Day NZ 2.0 reads collection dates from Auckland Council's own collection-day page, which the person opens and uses inside the app. A council dataset would let the app work out the collection day on the phone instead, with no address leaving the device.

## Background

- No open dataset or API for household collection days exists.
- [data.govt.nz request 747](https://data.govt.nz/datasetrequest/show/747) (May 2022): council offered "the shapefile with council's rubbish and recycling collection days" and asked what it was for. The requester never replied.
- [data.govt.nz request 304](https://data.govt.nz/datasetrequest/show/304) (2017): council said there was no API and raised capacity concerns.
- Checked again on 29 November 2026: there is still no collection-day dataset on data.govt.nz or among Auckland Council's published ArcGIS items, and a search of FYI.org.nz found no released copy. Council's ArcGIS organisation holds only its waste Request for Service layers and maps (contract areas, plus test and demo copies). Their terms say they are for use only within council's Request for Service applications, so they aren't a source.
- Council's website refuses automated requests (its property API answers "Authorisation error. Current IP address logged."), so scraping it is not an option. The data has to come from council.

## How to send

- Auckland Council's [Request official information form](https://www.aucklandcouncil.govt.nz/en/about-auckland-council/privacy-official-information-requests/make-an-official-information-request/request-official-information.html), or email officialinformation@aucklandcouncil.govt.nz.
- Fill in your name and a contact before sending.
- Optional: add a short comment on request 747 pointing to your request, for example: "To answer council's question from May 2022: I'd use the collection-day shapefile in Bin Day NZ, a free bin reminder app that keeps everything on the phone. The data would ship inside the app, so the app would make no requests to council's systems. I've asked council for it under LGOIMA on [date]. Publishing the layer on council's open data site under CC BY 4.0, as Christchurch and Palmerston North do, would let anyone reuse it."
- Council has 20 working days to respond under the Act and can charge for large requests; the letter asks to be told of any charge first.

## Letter

Subject: Official information request: household collection-day data for reuse in a free reminder app

Kia ora,

Under the Local Government Official Information and Meetings Act 1987, I'm requesting the data behind council's "Find your rubbish, recycling and food scraps collection day" search, in a machine-readable form, and permission to reuse it.

1. The shapefile (or GeoJSON) of household collection areas, with each area's collection weekday and frequency for rubbish, recycling and food scraps. In reply to data.govt.nz request 747 (May 2022), council mentioned holding a "shapefile with council's rubbish and recycling collection days".
2. For fortnightly recycling, which weeks each area is collected, for example a reference date or an odd/even week flag.
3. The 2026–27 public holiday collection changes, if they are kept as a list.
4. The reuse terms, ideally Creative Commons Attribution 4.0 like council's other open data.

Request 747 asked what the data is for. I make Bin Day NZ, a free iPhone app that reminds people the night before their bins go out. It has no ads, no accounts and no tracking, and keeps everything on the phone. For 13 councils whose collection areas or days are open data, among them Christchurch, Palmerston North, New Plymouth and Gisborne, the app already suggests a household's dates from its address, worked out on the phone from data shipped inside the app. In Auckland, people either enter their dates by hand or open council's collection-day page inside the app, choose their property there, and the app reads the dates shown on that page.

With the dataset, the app would work out the collection day on the phone from the address's location. No address would leave the device, and the app would make no requests to council's systems: I would ship the data inside the app and update it when council publishes a new version. That also avoids the load concern council raised in request 304.

I'm happy to credit council in the app, follow any conditions you set, and update or remove the data on request. If an extract of the lists behind the search is easier than the shapefile, that works too. Please tell me the format and any charge before you start.

Ngā mihi,
[Your name]
[Email or phone]
Bin Day NZ: https://apps.apple.com/app/id6761326182

#!/usr/bin/env python3
"""Build the collection-area files the app uses to pick a schedule from an address.

Some councils publish their kerbside collection areas as open data under a Creative Commons
Attribution licence: a boundary for each area (or each rated property, or a line for each road) with
its collection weekday and, for fortnightly bins, which week. This script downloads those layers from the councils' own
ArcGIS services, turns every area into collection rules (bin, frequency and one known collection
date), simplifies the boundaries and writes one compact JSON file per council to
BinDayNZ/Resources/CollectionAreas. The app matches an address's map location (and, for a layer of
roads, its street name) against these files on the phone; no address is sent anywhere.

Usage: scripts/build-collection-areas.py [--cache DIR] [--today YYYY-MM-DD]
  --cache DIR   keep the raw downloads in DIR and reuse them on the next run
  --today       the build date (default: today in New Zealand). Anchors are written on or after it.

The script stops if a council's data no longer matches what the rules below assume, if a property
checked by hand against the council's own information comes out differently, or if the council
calendar a fortnight was read from has run out. Run it before each release and review the printed
summary and the diff. See docs/collection-area-data.md.

Never point this script at a council's website or address search: only at published open data.
"""
import argparse
import datetime
import json
import math
import re
import sys
import urllib.parse
import urllib.request
from collections import Counter
from pathlib import Path
from zoneinfo import ZoneInfo

NZ = ZoneInfo("Pacific/Auckland")
ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "BinDayNZ/Resources/CollectionAreas"
FORMAT = 1
E5 = 100_000            # coordinates are stored in units of 1e-5 degrees (about a metre)
TOLERANCE_M = 2.0       # boundary simplification; the app treats 30 m from an edge as uncertain
WEEKDAYS = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
USER_AGENT = "collection-areas-build/1.0"
CC_BY = ("CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/")
CC_BY_3_NZ = ("CC BY 3.0 NZ", "https://creativecommons.org/licenses/by/3.0/nz/")
CALENDAR_WARNING_DAYS = 60


class DataChanged(Exception):
    """The council's data no longer matches this script's assumptions; a person must look."""


# ---------------------------------------------------------------------------------------------
# Dates


def nz_date(epoch_ms):
    return datetime.datetime.fromtimestamp(epoch_ms / 1000, tz=NZ).date()


def weekday_index(name):
    name = (name or "").strip().lower()
    return WEEKDAYS.index(name) if name in WEEKDAYS else None


def next_on_or_after(start, weekday):
    return start + datetime.timedelta(days=(weekday - start.weekday()) % 7)


def advance(anchor, interval, start):
    """The first date on the anchor's cycle that is on or after `start`."""
    offset = (start - anchor).days % interval
    return start + datetime.timedelta(days=(interval - offset) % interval)


def rule(bin_type, frequency, anchor, today):
    interval = 7 if frequency == "weekly" else 14
    return {"bin": bin_type, "frequency": frequency, "anchor": advance(anchor, interval, today).isoformat()}


# Councils that name their weeks without dates ("Week 1", a red week, a Blue sticker) print the
# dates in a calendar. The rules below were read from those calendars and pin each named week to
# one of two fortnights: A, the week of Monday 5 January 2026 and every second week after it, and B,
# the weeks in between (from Monday 12 January 2026). A calendar covers a year or so: a council's
# `valid_until` is the last day its calendars showed, and the app offers no dates after it.
WEEK_A = datetime.date(2026, 1, 5)
WEEK_B = datetime.date(2026, 1, 12)


def in_week(week_start, weekday):
    """The day `weekday` (0 is Monday) of the week starting on Monday `week_start`."""
    return week_start + datetime.timedelta(days=weekday)


# ---------------------------------------------------------------------------------------------
# Christchurch City Council
#
# Separate refuse (red), recycling (yellow) and organics (green) layers, each with Day, Frequency and,
# for fortnightly bins, WeekNumber 1 or 2 ("Week One"/"Week Two"). Red and yellow alternate. The
# phase below was read from the layers' ValidFrom dates (each area's first collection, on its own
# weekday, 2009-2020) and confirmed against the council's own lookup on 28 November 2026: a Week Two,
# Friday property had recycling next on Friday 11 December 2026.

CCC_WEEK_ZERO = datetime.date(2025, 12, 29)  # a Monday; weeks are counted in pairs from here
# (bin, WeekNumber) -> which week of the pair (0 or 1) the bin is collected in.
CCC_PARITY = {("recycling", 1): 0, ("recycling", 2): 1, ("rubbish", 1): 1, ("rubbish", 2): 0}


def ccc_rules(bin_type):
    def rules(props, today):
        if props.get("Status") != "Current":
            return None  # not today's map
        if props.get("Type") != "Kerbside":
            return []  # depots and collection points
        weekday = weekday_index(props.get("Day"))
        frequency = (props.get("Frequency") or "").strip().lower()
        if weekday is None:
            return []
        if frequency == "weekly":
            return [rule(bin_type, "weekly", next_on_or_after(today, weekday), today)]
        if frequency != "fortnightly":
            return []  # "Not Collected", "Daily" (inner city) and anything new are left to the person
        parity = CCC_PARITY.get((bin_type, props.get("WeekNumber")))
        if parity is None:
            return []
        first_week = CCC_WEEK_ZERO + datetime.timedelta(days=7 * parity)
        return [rule(bin_type, "fortnightly", first_week + datetime.timedelta(days=weekday), today)]
    return rules


def ccc_phase_check(layers):
    """Areas whose first collection (ValidFrom) fell on their weekday must agree with CCC_PARITY."""
    for name, bin_type in (("refuse", "rubbish"), ("recycling", "recycling")):
        agree = total = 0
        for feature in layers[name]:
            props = feature["properties"]
            parity = CCC_PARITY.get((bin_type, props.get("WeekNumber")))
            weekday = weekday_index(props.get("Day"))
            if parity is None or weekday is None or props.get("ValidFrom") is None:
                continue
            start = nz_date(props["ValidFrom"])
            if start.weekday() != weekday:
                continue
            total += 1
            weeks = (start - CCC_WEEK_ZERO).days // 7
            agree += (weeks % 2) == parity
        print(f"    {name}: {agree}/{total} areas' first collections agree with the week phase")
        if total == 0 or agree / total < 0.9:
            raise DataChanged(f"Christchurch {name} week phase no longer matches ValidFrom dates")


# ---------------------------------------------------------------------------------------------
# Palmerston North City Council
#
# One layer: rubbish bags weekly on BAG_DAY; recycling alternates between the wheelie bin and the
# glass crate on RECYCLE_DAY. The council refreshes CollDescr ("Bin next week / Crate week after
# that") against CollectionDate, so the week after CollectionDate fixes the fortnight. Rows whose
# BIN_WEEK disagrees with that description, and areas outside the collection area, get no recycling.

def pncc_prepare(features, today):
    dates = {f["properties"].get("CollectionDate") for f in features}
    if len(dates) != 1 or None in dates:
        raise DataChanged(f"Palmerston North CollectionDate is not one date: {dates}")
    stamp = nz_date(dates.pop())
    if abs((stamp - today).days) > 7:
        raise DataChanged(f"Palmerston North CollectionDate {stamp} is not within a week of {today}")
    next_monday = stamp + datetime.timedelta(days=7 - stamp.weekday())
    regular = Counter((f["properties"].get("BIN_WEEK"), f["properties"].get("CollDescr"))
                      for f in features if f["properties"].get("BIN_WEEK") in (1, 2))
    mapping = {}
    for (week, description), _ in regular.most_common():
        mapping.setdefault(week, description)
    if {mapping.get(1), mapping.get(2)} != {"Bin next week / Crate week after that", "Crate next week / Bin week after that"}:
        raise DataChanged(f"Palmerston North week descriptions changed: {regular}")
    return {"next_monday": next_monday, "mapping": mapping}


def pncc_rules(props, today, context):
    description = props.get("DESCRIPTION") or ""
    if "outside collection area" in description.lower():
        return []
    bag_day = weekday_index(props.get("BAG_DAY"))
    if bag_day is None:
        return []
    rules = [rule("rubbish", "weekly", next_on_or_after(today, bag_day), today)]
    recycle_day = weekday_index(props.get("RECYCLE_DAY"))
    summary = props.get("CollDescr")
    if recycle_day is None:
        return rules
    if summary == "Bin and Crate every week":
        start = next_on_or_after(today, recycle_day)
        return rules + [rule("recycling", "weekly", start, today), rule("glass", "weekly", start, today)]
    week = props.get("BIN_WEEK")
    if week not in (1, 2) or context["mapping"][week] != summary:
        return rules
    next_week_day = context["next_monday"] + datetime.timedelta(days=recycle_day)
    following = next_week_day + datetime.timedelta(days=7)
    bin_first = summary.startswith("Bin next week")
    return rules + [
        rule("recycling", "fortnightly", next_week_day if bin_first else following, today),
        rule("glass", "fortnightly", following if bin_first else next_week_day, today),
    ]


# ---------------------------------------------------------------------------------------------
# Marlborough District Council
#
# One layer, refreshed daily, with each area's next waste and next recycling dates. Waste (red lid)
# and recycling (yellow lid, with the glass crate) alternate weeks. Inner-city "Daily" areas are left
# to the person.

def marlborough_rules(props, today):
    weekday = weekday_index(props.get("CollectionDay"))
    waste, recycling = props.get("NextWasteCollectionDate"), props.get("NextRecyclingCollectionDate")
    if weekday is None or waste is None or recycling is None:
        return []
    waste, recycling = nz_date(waste), nz_date(recycling)
    if waste.weekday() != weekday or recycling.weekday() != weekday or abs((waste - recycling).days) != 7:
        raise DataChanged(f"Marlborough area {props.get('AreaName')} dates {waste}/{recycling} don't alternate on its day")
    return [rule("rubbish", "fortnightly", waste, today),
            rule("recycling", "fortnightly", recycling, today),
            rule("glass", "fortnightly", recycling, today)]


# ---------------------------------------------------------------------------------------------
# Taupō District Council
#
# One layer of zones with their collection day. In urban areas rubbish (bags with a pre-paid
# sticker) and recycling (three containers, one of them for glass) go out weekly, so no fortnight is
# needed. Zones collected twice a week ("Tuesday & Friday", "Wed & Friday") are left to the person.

def taupo_rules(props, today):
    weekday = weekday_index(props.get("Collection_Day"))
    if weekday is None:
        return []
    first = next_on_or_after(today, weekday)
    return [rule(bin_type, "weekly", first, today) for bin_type in ("rubbish", "recycling", "glass")]


# ---------------------------------------------------------------------------------------------
# Waimakariri District Council
#
# One layer of collection areas with the collection day (some with "Small Lane" or "Early
# Collection" after it) and Week 1 or Week 2. Organics go out weekly; the recycling and rubbish
# bins alternate. The council's 2026 calendar puts Week 1 recycling in fortnight A and Week 1
# rubbish in B, and Week 2 the other way round. "Week 1 - Limited Services apply" areas (Ohoka,
# Southbrook) are left to the person. Organics and rubbish bins are optional, so a person without
# one removes it from the draft.

WAIMAKARIRI_WEEKS = {"Week 1": (WEEK_A, WEEK_B), "Week 2": (WEEK_B, WEEK_A)}  # recycling, rubbish
WAIMAKARIRI_DAY = re.compile(r"(Monday|Tuesday|Wednesday|Thursday|Friday)(?: Small Lane| Early Collection)?")
WAIMAKARIRI_AREAS = ("Current Collection Area", "Private Lane Collection Area")


def waimakariri_rules(props, today):
    day = WAIMAKARIRI_DAY.fullmatch((props.get("CollectionDay") or "").strip())
    weeks = WAIMAKARIRI_WEEKS.get((props.get("CollectionWeek") or "").strip())
    if props.get("AreaType") not in WAIMAKARIRI_AREAS or not day or not weeks:
        return []
    weekday = weekday_index(day.group(1))
    recycling, rubbish = weeks
    return [rule("rubbish", "fortnightly", in_week(rubbish, weekday), today),
            rule("recycling", "fortnightly", in_week(recycling, weekday), today),
            rule("organics", "weekly", next_on_or_after(today, weekday), today)]


# ---------------------------------------------------------------------------------------------
# Invercargill City, Southland District and Gore District Councils
#
# One layer, published by Environment Southland for the three councils, with each area's council,
# collection day and Week 1 or 2. Each council prints its own calendars, and the week numbers mean
# different things in each (2026 and 2027 calendars, which run on without a break):
# - Invercargill: rubbish weekly; the yellow recycling bin in fortnight B for Week 1 and A for
#   Week 2. "CBD" areas (Week 0) are left to the person.
# - Southland District: recycling and rubbish alternate; Week 1 has recycling in B and rubbish in A,
#   Week 2 the other way round.
# - Gore: recycling and rubbish alternate; the calendar gives Monday and Tuesday areas recycling in A
#   and rubbish in B, and Wednesday and Thursday areas the other way round. The data marks those
#   Week 1 and Week 2; the build stops if that pairing changes.

SOUTHLAND = "https://services3.arcgis.com/v5RzLI7nHYeFImL4/arcgis/rest/services/SouthlandRefuseCollectionDays/FeatureServer/0"
SOUTHLAND_ITEM = "https://www.arcgis.com/home/item.html?id=3cb7eb47f21741ccae60500d984e7c19"
SOUTHLAND_DATASET = "Southland Refuse Collection Days (Environment Southland)"


def southland_rules(weeks, rubbish_weekly=False, days_by_week=None):
    """`weeks` maps the data's Week to the (recycling, rubbish) fortnights."""
    def rules(props, today):
        weekday = weekday_index(props.get("Day"))
        week = props.get("Week")
        if weekday is None or week not in weeks:
            return []
        if days_by_week and weekday not in days_by_week[week]:
            raise DataChanged(f"{props.get('Council')}: a {props.get('Day')} area is Week {week}, which its calendar doesn't have")
        recycling, rubbish = weeks[week]
        rubbish_rule = (rule("rubbish", "weekly", next_on_or_after(today, weekday), today) if rubbish_weekly
                        else rule("rubbish", "fortnightly", in_week(rubbish, weekday), today))
        return [rubbish_rule, rule("recycling", "fortnightly", in_week(recycling, weekday), today)]
    return rules


def southland_council(name):
    return lambda props: props.get("Council") == name


# ---------------------------------------------------------------------------------------------
# Masterton, Carterton and South Wairarapa District Councils
#
# One layer of zones for the three councils (TLA MDC, CDC, SWDC), published on Masterton District
# Council's map server: the rubbish day, and the sticker week the recycling wheelie bin and the
# glass crate go out in. Rubbish bags go out weekly, and everything goes out on the rubbish day. The
# councils' shared 2026/27 calendars mark red and blue weeks, red being fortnight B (12 January 2026
# ... 28 December 2026, 11 January 2027). Week 1 is red and week 2 blue. South Wairarapa's calendar
# puts every wheelie bin out in red weeks, so its zones must all be week 1.

WAIRARAPA = "https://gis.mstn.govt.nz/arcgis/rest/services/PropertyAndBoundaries/RubbishCollectionZones/MapServer/0"
WAIRARAPA_ITEM = "https://www.arcgis.com/home/item.html?id=df36ed771684408496f78aee7de2ec18"
WAIRARAPA_WEEKS = {"1": WEEK_B, "2": WEEK_A}


def wairarapa_rules(bin_weeks=("1", "2")):
    def rules(props, today):
        weekday = weekday_index(props.get("Rubbish"))
        if weekday is None:
            return []
        wheelie, crate = props.get("WheelieBin"), props.get("GlassCrate")
        if wheelie not in bin_weeks or {wheelie, crate} != {"1", "2"}:
            raise DataChanged(f"Wairarapa zone {props.get('OBJECTID')} ({props.get('TLA')}): wheelie bin week {wheelie!r}, crate week {crate!r}")
        return [rule("rubbish", "weekly", next_on_or_after(today, weekday), today),
                rule("recycling", "fortnightly", in_week(WAIRARAPA_WEEKS[wheelie], weekday), today),
                rule("glass", "fortnightly", in_week(WAIRARAPA_WEEKS[crate], weekday), today)]
    return rules


def wairarapa_council(tla):
    return lambda props: props.get("TLA") == tla


# ---------------------------------------------------------------------------------------------
# New Plymouth District Council
#
# The rated refuse properties layer: each property that pays for kerbside collection, with its
# collection day and its week sticker, Blue or Yellow. The food scraps bin goes out weekly. The
# council's 2026/27 calendars (October 2026 to September 2027) put recycling in fortnight A for
# Yellow and B for Blue, and glass and landfill rubbish together in the other week. Properties with
# the same rules are merged into blocks, so the file holds no property boundaries. NewCollect is
# the day after any route change; the build stops if one is coming.

NPDC_WEEKS = {"Yellow": (WEEK_A, WEEK_B), "Blue": (WEEK_B, WEEK_A)}  # recycling, glass and landfill


def npdc_rules(props, today):
    weekday = weekday_index(props.get("CollectDay"))
    weeks = NPDC_WEEKS.get(props.get("Week"))
    if props.get("NewCollect") != props.get("CollectDay"):
        raise DataChanged(f"New Plymouth property {props.get('OBJECTID')} moves from {props.get('CollectDay')} to {props.get('NewCollect')}")
    if weekday is None or weeks is None:
        return []
    recycling, landfill = weeks
    return [rule("rubbish", "fortnightly", in_week(landfill, weekday), today),
            rule("recycling", "fortnightly", in_week(recycling, weekday), today),
            rule("glass", "fortnightly", in_week(landfill, weekday), today),
            rule("foodScraps", "weekly", next_on_or_after(today, weekday), today)]


# ---------------------------------------------------------------------------------------------
# Gisborne District Council
#
# One layer of road lines, each with its road name, collection area and collection day; the
# council's own Refuse & Recycling map shows the same layer. Rubbish (stickered bags) and recycling
# (crates, glass kept apart) go out weekly on the road's day, public holidays included. The app
# matches an address's street to the road name, so the file keeps the names. The build stops if an
# area appears or changes day, so a person can check what is collected there.

GISBORNE_AREAS = {
    "City Centre, Te Hapara": "Wednesday",
    "Inner Kaiti, Whataupoko": "Tuesday",
    "Mangapapa, Lytton West": "Thursday",
    "Outer Kaiti, Wainui, Makorori": "Monday",
    "Poverty Bay Flats": "Friday",
    "Ruatoria Township": "Wednesday",
}


def gisborne_rules(props, today):
    area, day = props.get("CollectionArea"), props.get("TRASH_DAY")
    if area not in GISBORNE_AREAS or GISBORNE_AREAS[area] != day:
        raise DataChanged(f"Gisborne road {props.get('ROADNAME')!r}: collection area {area!r} on {day!r} is new; "
                          "check what the council collects there and update GISBORNE_AREAS")
    first = next_on_or_after(today, weekday_index(day))
    return [rule(bin_type, "weekly", first, today) for bin_type in ("rubbish", "recycling")]


# ---------------------------------------------------------------------------------------------
# Sources
#
# Optional keys: "licence" (default CC BY 4.0); "select", which keeps one council's features from a
# shared layer; "valid_until", the last day of the calendars a fortnight was read from;
# "disagreements", places where the data contradicts the council's own information, whose area is
# left to the person (the build stops when the data there changes); "points", properties checked
# by hand; "dissolve", which merges features with the same rules (property layers); "roads", the
# field holding the road name in a layer of road lines; "outFields".

COUNCILS = [
    {
        "councilId": "christchurch-city-council",
        "publisher": "Christchurch City Council",
        "datasets": ["Refuse Collection (OpenData)", "Recycling Collection (OpenData)", "Organic Collection (OpenData)"],
        "url": "https://opendata-christchurchcity.hub.arcgis.com/",
        "layers": [
            ("refuse", "https://gis.ccc.govt.nz/server/rest/services/OpenData/SiteUtility/FeatureServer/13", ccc_rules("rubbish")),
            ("recycling", "https://gis.ccc.govt.nz/server/rest/services/OpenData/SiteUtility/FeatureServer/12", ccc_rules("recycling")),
            ("organics", "https://gis.ccc.govt.nz/server/rest/services/OpenData/SiteUtility/FeatureServer/8", ccc_rules("organics")),
        ],
        "check": ccc_phase_check,
        # Checked by hand against the council's own lookup on 28 November 2026.
        "points": [
            {"lon": 172.59103, "lat": -43.51378, "from": "2026-11-28",
             "expect": {"recycling": ("fortnightly", "2026-12-11"), "organics": ("weekly", "2026-12-04")}},
        ],
    },
    {
        "councilId": "palmerston-north-city-council",
        "publisher": "Palmerston North City Council",
        "datasets": ["PNCC Refuse Collection"],
        "url": "https://catalogue.data.govt.nz/dataset/pncc-refuse-collection",
        "layers": [("collection", "https://geosite.pncc.govt.nz/arcgis/rest/services/Public/WEB_Refuse/MapServer/0", pncc_rules)],
        "prepare": pncc_prepare,
    },
    {
        "councilId": "marlborough-district-council",
        "publisher": "Marlborough District Council",
        "datasets": ["Recycling/Waste Collection Day"],
        "url": "https://data-marlborough.opendata.arcgis.com/datasets/marlborough::recycling-waste-collection-day",
        "layers": [("collection", "https://gis.marlborough.govt.nz/server/rest/services/OpenData/OpenData3/MapServer/3", marlborough_rules)],
    },
    {
        "councilId": "taupo-district-council",
        "publisher": "Taupō District Council",
        "datasets": ["Refuse Collection"],
        "url": "https://www.arcgis.com/home/item.html?id=afb17180a3df48c885bf71e83401aa5b",
        "layers": [("collection", "https://services7.arcgis.com/S7DHOirgbYgdtrbR/arcgis/rest/services/Refuse_Collection/FeatureServer/0", taupo_rules)],
    },
    {
        "councilId": "waimakariri-district-council",
        "publisher": "Waimakariri District Council",
        "datasets": ["Kerbside Collection Areas"],
        "url": "https://www.arcgis.com/home/item.html?id=d1b73145c7e14c4d9f66aab91ec9fca4",
        "layers": [("collection", "https://gisservices.waimakariri.govt.nz/arcgis/rest/services/KerbsideCollection/KerbsideCollection/MapServer/2", waimakariri_rules)],
        "valid_until": "2026-12-31",
    },
    {
        "councilId": "invercargill-city-council",
        "publisher": "Invercargill City Council",
        "datasets": [SOUTHLAND_DATASET],
        "url": SOUTHLAND_ITEM,
        "layers": [("collection", SOUTHLAND, southland_rules({1: (WEEK_B, None), 2: (WEEK_A, None)}, rubbish_weekly=True))],
        "select": southland_council("Invercargill City Council"),
        "valid_until": "2027-12-31",
        # The council's page puts Bluff on Wednesday, Week Two; its Week Two calendar gives the dates.
        "points": [
            {"lon": 168.347941, "lat": -46.600826, "from": "2026-11-28",
             "expect": {"rubbish": ("weekly", "2026-12-02"), "recycling": ("fortnightly", "2026-12-09")}},
        ],
    },
    {
        "councilId": "southland-district-council",
        "publisher": "Southland District Council",
        "datasets": [SOUTHLAND_DATASET],
        "url": SOUTHLAND_ITEM,
        "layers": [("collection", SOUTHLAND, southland_rules({1: (WEEK_B, WEEK_A), 2: (WEEK_A, WEEK_B)}))],
        "select": southland_council("Southland District Council"),
        "valid_until": "2027-12-31",
        # The data puts Te Anau in a Monday, Week 2 area; the council's 2026 and 2027 calendars list
        # Te Anau as Monday, Week One.
        "disagreements": [
            {"place": "Te Anau", "lon": 167.7183, "lat": -45.4147, "data": {"Day": "Monday", "Week": 2}},
        ],
        # Winton is Monday, Week 2 in the data and in the council's calendars.
        "points": [
            {"lon": 168.328864, "lat": -46.153273, "from": "2026-11-28",
             "expect": {"rubbish": ("fortnightly", "2026-11-30"), "recycling": ("fortnightly", "2026-12-07")}},
        ],
    },
    {
        "councilId": "gore-district-council",
        "publisher": "Gore District Council",
        "datasets": [SOUTHLAND_DATASET],
        "url": SOUTHLAND_ITEM,
        "layers": [("collection", SOUTHLAND, southland_rules({1: (WEEK_A, WEEK_B), 2: (WEEK_B, WEEK_A)},
                                                             days_by_week={1: {0, 1}, 2: {2, 3}}))],
        "select": southland_council("Gore District Council"),
        "valid_until": "2027-12-31",
    },
    {
        "councilId": "masterton-district-council",
        "publisher": "Masterton District Council",
        "datasets": ["Masterton Rubbish Collection Zones"],
        "url": WAIRARAPA_ITEM,
        "licence": CC_BY_3_NZ,
        "layers": [("collection", WAIRARAPA, wairarapa_rules())],
        "select": wairarapa_council("MDC"),
        "valid_until": "2027-03-31",
    },
    {
        "councilId": "carterton-district-council",
        "publisher": "Masterton District Council",
        "datasets": ["Masterton Rubbish Collection Zones"],
        "url": WAIRARAPA_ITEM,
        "licence": CC_BY_3_NZ,
        "layers": [("collection", WAIRARAPA, wairarapa_rules())],
        "select": wairarapa_council("CDC"),
        "valid_until": "2027-03-31",
    },
    {
        "councilId": "south-wairarapa-district-council",
        "publisher": "Masterton District Council",
        "datasets": ["Masterton Rubbish Collection Zones"],
        "url": WAIRARAPA_ITEM,
        "licence": CC_BY_3_NZ,
        "layers": [("collection", WAIRARAPA, wairarapa_rules(bin_weeks=("1",)))],
        "select": wairarapa_council("SWDC"),
        "valid_until": "2027-03-31",
    },
    {
        "councilId": "new-plymouth-district-council",
        "publisher": "New Plymouth District Council",
        "datasets": ["NPDC Cadastral: Rated Refuse Properties"],
        "url": "https://www.arcgis.com/home/item.html?id=4e3edebb805b46588fac4e7b3a26e93f",
        "layers": [("collection", "https://services2.arcgis.com/JthOmqz8HxPqljUO/arcgis/rest/services/OpenData_Cadastral/FeatureServer/2", npdc_rules)],
        "outFields": "OBJECTID,Week,CollectDay,NewCollect",
        "dissolve": True,
        "valid_until": "2027-09-30",
    },
    {
        "councilId": "gisborne-district-council",
        "publisher": "Gisborne District Council",
        "datasets": ["Refuse and Recycling Collection Day"],
        "url": "https://www.arcgis.com/home/item.html?id=d27ecbb6a0c24a338bb50b27acc1dc0f",
        "layers": [("collection", "https://services7.arcgis.com/8G10QCd84QpdcTJ9/arcgis/rest/services/refuse_recycling/FeatureServer/1", gisborne_rules)],
        "outFields": "OBJECTID,ROADNAME,CollectionArea,TRASH_DAY",
        "roads": "ROADNAME",
    },
]


# ---------------------------------------------------------------------------------------------
# Download

_downloads = {}


def query(url, params):
    request = urllib.request.Request(url + "/query?" + urllib.parse.urlencode(params), headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=300) as response:
        data = json.loads(response.read())
    if "error" in data:
        raise DataChanged(f"{url}: {data['error']}")
    return data


def has_more(data):
    return bool(data.get("exceededTransferLimit") or (data.get("properties") or {}).get("exceededTransferLimit"))


def fetch(url, cache, out_fields="*"):
    """Every feature of a layer, in pages when the service caps one response. Layers shared by
    several councils are downloaded once."""
    key = (url, out_fields)
    if key in _downloads:
        return _downloads[key]
    slug = re.sub(r"[^A-Za-z0-9]+", "-", url.split("://", 1)[-1]).strip("-")
    path = cache / f"{slug}.geojson" if cache else None
    if path and path.exists():
        data = json.loads(path.read_text())
    else:
        base = {"where": "1=1", "outFields": out_fields, "returnGeometry": "true", "outSR": "4326",
                "geometryPrecision": "7", "f": "geojson"}
        data = query(url, base)
        if has_more(data):
            page, features, seen = len(data["features"]), [], set()
            while True:
                part = query(url, {**base, "orderByFields": "OBJECTID", "resultOffset": str(len(features)),
                                   "resultRecordCount": str(page)})
                ids = {f.get("id", (f.get("properties") or {}).get("OBJECTID")) for f in part["features"]}
                if not part["features"] or None in ids or ids & seen:
                    raise DataChanged(f"{url}: paging returned no new features after {len(features)}")
                seen |= ids
                features += part["features"]
                if not has_more(part):
                    break
            data = {"type": "FeatureCollection", "features": features}
        if path:
            path.write_text(json.dumps(data))
    _downloads[key] = data
    return data


# ---------------------------------------------------------------------------------------------
# Geometry


def polygons_of(geometry):
    """Each polygon's rings, the first one its outline and any others its holes."""
    if not geometry:
        return []
    if geometry["type"] == "Polygon":
        return [geometry["coordinates"]]
    if geometry["type"] == "MultiPolygon":
        return list(geometry["coordinates"])
    return []


def rings_of(geometry):
    return [ring for polygon in polygons_of(geometry) for ring in polygon]


def lines_of(geometry):
    """The parts of a road line, as [lon, lat] lists."""
    if not geometry:
        return []
    if geometry["type"] == "LineString":
        return [geometry["coordinates"]]
    if geometry["type"] == "MultiLineString":
        return list(geometry["coordinates"])
    return []


def simplify(ring, tolerance_m, closed=True):
    """Douglas-Peucker in local metres, on a closed ring or (closed=False) an open line."""
    if len(ring) < (5 if closed else 3):
        return ring
    lat0 = math.radians(sum(p[1] for p in ring) / len(ring))
    kx, ky = 111_320.0 * math.cos(lat0), 110_540.0
    pts = [(p[0] * kx, p[1] * ky) for p in ring]
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    if closed:
        # Split the closed ring at the point farthest from its start so both halves have a real base.
        far = max(range(len(pts)), key=lambda i: (pts[i][0] - pts[0][0]) ** 2 + (pts[i][1] - pts[0][1]) ** 2)
        keep[far] = True
        stack = [(0, far), (far, len(pts) - 1)]
    else:
        stack = [(0, len(pts) - 1)]
    tol2 = tolerance_m ** 2
    while stack:
        a, b = stack.pop()
        if b - a < 2:
            continue
        ax, ay = pts[a]
        bx, by = pts[b]
        dx, dy = bx - ax, by - ay
        length2 = dx * dx + dy * dy
        best, best_d = -1, -1.0
        for i in range(a + 1, b):
            px, py = pts[i]
            if length2 == 0:
                d = (px - ax) ** 2 + (py - ay) ** 2
            else:
                t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / length2))
                d = (px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2
            if d > best_d:
                best, best_d = i, d
        if best_d > tol2:
            keep[best] = True
            stack.append((a, best))
            stack.append((best, b))
    return [p for p, k in zip(ring, keep) if k]


def encode_ring(ring):
    """Quantise to 1e-5 degrees and delta-encode as a flat [x0, y0, dx, dy, ...] list."""
    points = quantise(ring)
    if points[0] != points[-1]:
        points.append(points[0])
    if len(points) < 4:
        return None
    return delta_encoded(points), points


def encode_line(line):
    """Like encode_ring, for an open line of at least two distinct points."""
    points = quantise(line)
    return (delta_encoded(points), points) if len(points) >= 2 else None


def quantise(points):
    """[lon, lat] points in 1e-5 degree units, without repeats in a row."""
    result = []
    for p in points:
        q = (round(p[0] * E5), round(p[1] * E5))
        if not result or result[-1] != q:
            result.append(q)
    return result


def delta_encoded(points):
    flat, previous = [], (0, 0)
    for x, y in points:
        flat += [x - previous[0], y - previous[1]]
        previous = (x, y)
    return flat


def contains(points_by_ring, x, y):
    inside = False
    for points in points_by_ring:
        j = len(points) - 1
        for i in range(len(points)):
            xi, yi = points[i]
            xj, yj = points[j]
            if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
                inside = not inside
            j = i
    return inside


def twice_area(points):
    return sum(points[i - 1][0] * p[1] - p[0] * points[i - 1][1] for i, p in enumerate(points))


def quantised(ring):
    points = quantise(ring)
    while len(points) > 1 and points[0] == points[-1]:
        points.pop()
    return points


def corner_splitter(edges, tolerance=1.5, cell=32):
    """A function that splits an edge at the ends of other edges lying on it (within `tolerance`
    units), so a side that runs past several neighbours' corners meets each neighbour edge to edge."""
    grid = {}
    for vertex in {p for edge in edges for p in edge}:
        grid.setdefault((vertex[0] // cell, vertex[1] // cell), []).append(vertex)

    def split(a, b):
        (x0, x1), (y0, y1) = sorted((a[0], b[0])), sorted((a[1], b[1]))
        dx, dy = b[0] - a[0], b[1] - a[1]
        length2 = dx * dx + dy * dy
        splits = []
        for cx in range(int((x0 - tolerance) // cell), int((x1 + tolerance) // cell) + 1):
            for cy in range(int((y0 - tolerance) // cell), int((y1 + tolerance) // cell) + 1):
                for v in grid.get((cx, cy), ()):
                    if v == a or v == b or not (x0 - tolerance <= v[0] <= x1 + tolerance and y0 - tolerance <= v[1] <= y1 + tolerance):
                        continue
                    t = ((v[0] - a[0]) * dx + (v[1] - a[1]) * dy) / length2
                    if 0 < t < 1 and (a[0] + t * dx - v[0]) ** 2 + (a[1] + t * dy - v[1]) ** 2 <= tolerance ** 2:
                        splits.append((t, v))
        chain = [a] + [v for _, v in sorted(splits)] + [b]
        return list(zip(chain, chain[1:]))
    return split


def net_edges(counts):
    """The directed edges left once each edge cancels the same edge run the other way."""
    return {(a, b): n - counts.get((b, a), 0) for (a, b), n in counts.items() if n > counts.get((b, a), 0)}


def snapper(points, tolerance=1.5, cell=4):
    """Maps each point to the first point (in sorted order) within `tolerance` units of it, so two
    parcels' corners that should be one point are one point."""
    grid, mapping = {}, {}
    for p in sorted(points):
        cx, cy = p[0] // cell, p[1] // cell
        best = None
        for gx in range(cx - 1, cx + 2):
            for gy in range(cy - 1, cy + 2):
                for q in grid.get((gx, gy), ()):
                    d = (q[0] - p[0]) ** 2 + (q[1] - p[1]) ** 2
                    if d <= tolerance ** 2 and (best is None or (d, q) < best):
                        best = (d, q)
        if best:
            mapping[p] = best[1]
        else:
            mapping[p] = p
            grid.setdefault((cx, cy), []).append(p)
    return mapping


def union(polygons):
    """The outline of polygons that meet along shared edges (land parcels), as closed rings of E5
    points; even-odd over the rings is the union. Corners within a metre or so are first made one
    point, and every ring is turned so the inside is on its left.
    An edge two neighbours share then runs both ways and cancels; a side that runs past neighbours'
    corners is split at them first. Of what is left, an edge is on the outline when no other polygon
    lies just to its right, which drops the edges of overlapping and nested polygons. Returns what
    join_rings returns."""
    quantised_polygons = [[quantised(ring) for ring in polygon] for polygon in polygons]
    snap = snapper({p for polygon in quantised_polygons for ring in polygon for p in ring})
    shapes, seen = [], set()
    for polygon in quantised_polygons:
        rings = []
        for index, ring in enumerate(polygon):
            points = []
            for p in ring:
                if not points or points[-1] != snap[p]:
                    points.append(snap[p])
            while len(points) > 1 and points[0] == points[-1]:
                points.pop()
            area = twice_area(points) if len(points) >= 3 else 0
            if area == 0:
                if index == 0:
                    break
                continue
            if (area > 0) != (index == 0):  # outlines anticlockwise, holes clockwise
                points.reverse()
            rings.append(points)
        key = frozenset(edge for points in rings for edge in zip(points, points[1:] + points[:1]))
        if rings and key not in seen:  # the same parcel twice
            seen.add(key)
            shapes.append(rings)
    counts, owners = Counter(), {}
    for i, rings in enumerate(shapes):
        for points in rings:
            for edge in zip(points, points[1:] + points[:1]):
                counts[edge] += 1
                owners.setdefault(edge, set()).add(i)
    edges = net_edges(counts)
    split, pieces, piece_owners = corner_splitter(list(edges)), Counter(), {}
    for edge, n in edges.items():
        for piece in split(*edge):
            pieces[piece] += n
            piece_owners.setdefault(piece, set()).update(owners[edge])
    edges = net_edges(pieces)

    cell, index, boxes = 256, {}, []
    for i, rings in enumerate(shapes):
        xs, ys = [p[0] for p in rings[0]], [p[1] for p in rings[0]]
        boxes.append((min(xs), min(ys), max(xs), max(ys)))
        for cx in range(min(xs) // cell, max(xs) // cell + 1):
            for cy in range(min(ys) // cell, max(ys) // cell + 1):
                index.setdefault((cx, cy), []).append(i)

    def covered(x, y, owners):
        """Whether a polygon other than the edge's own covers the point."""
        return any(i not in owners and boxes[i][0] <= x <= boxes[i][2] and boxes[i][1] <= y <= boxes[i][3]
                   and contains(shapes[i], x, y) for i in index.get((int(x // cell), int(y // cell)), ()))

    outline = []
    for a, b in sorted(edges):
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dy)
        if not covered((a[0] + b[0]) / 2 + dy / length * 0.25, (a[1] + b[1]) / 2 - dx / length * 0.25, piece_owners[(a, b)]):
            outline.append((a, b))
    return join_rings(outline)


def join_rings(edges, limit=100):
    """Follows edges end to start into closed rings. Where an outline breaks (parcels that almost
    meet), each loose end is first joined to the nearest loose start. Returns the rings, how many
    breaks were joined and the longest join, in units."""
    out_count, in_count = Counter(a for a, _ in edges), Counter(b for _, b in edges)
    ends = sorted(v for v in in_count for _ in range(in_count[v] - out_count.get(v, 0)))
    starts = sorted(v for v in out_count for _ in range(out_count[v] - in_count.get(v, 0)))
    joins = []
    for v in ends:
        w = min(starts, key=lambda w: ((w[0] - v[0]) ** 2 + (w[1] - v[1]) ** 2, w))
        starts.remove(w)
        joins.append((v, w))
    longest = max((math.dist(v, w) for v, w in joins), default=0)
    if longest > limit:
        raise DataChanged(f"merging properties left a break of {longest:.0f} units; look at the data near {joins}")
    following = {}
    for a, b in sorted(list(edges) + joins):
        following.setdefault(a, []).append(b)
    rings = []
    for start in sorted(following):
        while following[start]:
            ring, current = [start], following[start].pop()
            while current != start:  # every other point has as many edges out as in
                ring.append(current)
                current = following[current].pop()
            if len(ring) >= 3:
                rings.append(ring)
    return rings, len(joins), longest


def interior_point(polygon):
    """A point inside the polygon's outline and outside its holes (the middle of the first chord
    across its middle height), or None."""
    outline = quantised(polygon[0])
    if len(outline) < 3:
        return None
    holes = [quantised(ring) for ring in polygon[1:]]
    ys = sorted({p[1] for p in outline})
    middle = (ys[0] + ys[-1]) / 2 + 0.25
    crossings = []
    for i, (x1, y1) in enumerate(outline):
        x0, y0 = outline[i - 1]
        if (y0 > middle) != (y1 > middle):
            crossings.append(x0 + (middle - y0) * (x1 - x0) / (y1 - y0))
    crossings.sort()
    if len(crossings) < 2:
        return None
    x = (crossings[0] + crossings[1]) / 2
    return (x, middle) if contains([outline], x, middle) and not contains(holes, x, middle) else None


# ---------------------------------------------------------------------------------------------
# Build


def area_record(area_id, rules, rings):
    """Simplifies and encodes rings ([lon, lat] lists); None when nothing is left."""
    encoded, absolute, vertices = [], [], 0
    for ring in rings:
        vertices += len(ring)
        result = encode_ring(simplify(ring, TOLERANCE_M))
        if result:
            encoded.append(result[0])
            absolute.append(result[1])
    if not encoded:
        return None, None, vertices
    xs = [p[0] for ring in absolute for p in ring]
    ys = [p[1] for ring in absolute for p in ring]
    return {"id": area_id, "rules": rules, "bbox": [min(xs), min(ys), max(xs), max(ys)], "rings": encoded}, absolute, vertices


def rules_for(make_rules, props, today, context):
    return make_rules(props, today, context) if context is not None else make_rules(props, today)


def areas_from_features(name, features, make_rules, today, context, disagreements):
    """One area per feature. An area whose rules are [] stays in the file with no rules: the app then
    knows a location in it has no published dates, instead of borrowing the dates of the area next
    door. Rules of None (not on today's map) and areas without a shape are dropped."""
    areas, decoded, unscheduled, dropped, vertices_in = [], [], 0, 0, 0
    for index, feature in enumerate(features):
        props = feature["properties"]
        rules = rules_for(make_rules, props, today, context)
        rings = rings_of(feature.get("geometry"))
        if rules is None or not rings:
            dropped += 1
            continue
        object_id = next((props[k] for k in props if k.lower() in ("objectid", "fid") or k.endswith("CollectionID")), index)
        area, absolute, vertices = area_record(f"{name}-{object_id}", rules, rings)
        vertices_in += vertices
        if area is None:
            dropped += 1
            continue
        for place in disagreements:
            if contains(absolute, round(place["lon"] * E5), round(place["lat"] * E5)):
                seen = {key: props.get(key) for key in place["data"]}
                if seen != place["data"]:
                    raise DataChanged(f"{place['place']}: the data now says {seen}. It used to disagree with the council's "
                                      "calendar there; check the two again and update the script")
                place["found"] = True
                area["rules"] = []
                print(f"    {place['place']}: the data ({seen}) disagrees with the council's calendar; area {area['id']} left to the person")
        unscheduled += not area["rules"]
        areas.append(area)
        decoded.append((area, absolute))
    return areas, decoded, unscheduled, dropped, vertices_in


def areas_by_dissolving(name, features, make_rules, today, context):
    """Merges features (properties) with the same rules into one area each. A sample of each
    group's properties must land inside its own merged area and not inside another group's."""
    groups, dropped = {}, 0
    for feature in features:
        rules = rules_for(make_rules, feature["properties"], today, context)
        polygons = polygons_of(feature.get("geometry"))
        if rules is None or not polygons:
            dropped += 1
            continue
        groups.setdefault(json.dumps(rules, sort_keys=True), (rules, []))[1].extend(polygons)
    merged, vertices_in = [], 0
    for index, (rules, polygons) in enumerate(groups[key] for key in sorted(groups)):
        rings, joins, longest = union(polygons)
        degrees = [[(x / E5, y / E5) for x, y in ring + ring[:1]] for ring in rings]
        area, absolute, vertices = area_record(f"{name}-{index}", rules, degrees)
        vertices_in += vertices
        if area is None:
            continue
        samples = [p for p in map(interior_point, polygons[:: max(1, len(polygons) // 2000)]) if p]
        merged.append((area, absolute, ring_index(absolute), samples, parcel_lookup(polygons), len(polygons), len(rings), joins, longest))
    for area, absolute, own, samples, _, count, outlines, joins, longest in merged:
        inside = sum(contains_indexed(own, x, y) for x, y in samples)
        # A property may also lie in another area because the council maps an overlapping property
        # there (the app then calls the location uncertain); anywhere else it is a merging error.
        overlaps = errors = 0
        for x, y in samples:
            for other in merged:
                if other[0] is not area and contains_indexed(other[2], x, y):
                    if other[4](x, y):
                        overlaps += 1
                    else:
                        errors += 1
        label = "; ".join(f"{r['bin']} {r['frequency']} from {r['anchor']}" for r in area["rules"][:2]) or "no dates"
        print(f"    {count} properties ({label}) -> {outlines} outlines; of {len(samples)} sampled, {inside} inside"
              + (f", {overlaps} overlapping another area's property" if overlaps else "")
              + (f", {errors} wrongly in another area" if errors else "")
              + (f"; {joins} breaks joined, the longest {longest:.0f} units" if joins else ""))
        if samples and (inside < 0.99 * len(samples) or errors > max(2, 0.01 * len(samples))):
            raise DataChanged(f"{name}: merged outlines don't match the properties ({inside} of {len(samples)} inside, {errors} elsewhere)")
    areas = [entry[0] for entry in merged]
    decoded = [(entry[0], entry[1]) for entry in merged]
    return areas, decoded, sum(not area["rules"] for area in areas), dropped, vertices_in


def roads_from_features(name, features, make_rules, today, context, road_field):
    """One record per road name and rules: the stretches of that road (simplified lines) collected
    on those days, so a road whose day changes partway along has a record for each day. The app
    matches the street in an address to these names."""
    groups, dropped = {}, 0
    for feature in features:
        props = feature["properties"]
        rules = rules_for(make_rules, props, today, context)
        road = " ".join((props.get(road_field) or "").upper().split())
        lines = lines_of(feature.get("geometry"))
        if rules is None or not road or not lines:
            dropped += 1
            continue
        groups.setdefault((road, json.dumps(rules, sort_keys=True)), (road, rules, []))[2].extend(lines)
    roads, decoded, vertices_in = [], [], 0
    for index, key in enumerate(sorted(groups)):
        road, rules, lines = groups[key]
        encoded, absolute = [], []
        for line in lines:
            vertices_in += len(line)
            result = encode_line(simplify(line, TOLERANCE_M, closed=False))
            if result:
                encoded.append(result[0])
                absolute.append(result[1])
        if not encoded:
            dropped += 1
            continue
        xs = [p[0] for line in absolute for p in line]
        ys = [p[1] for line in absolute for p in line]
        record = {"id": f"{name}-{index}", "road": road, "rules": rules, "bbox": [min(xs), min(ys), max(xs), max(ys)], "lines": encoded}
        roads.append(record)
        decoded.append((record, absolute))
    records_per_road = Counter(road for road, _ in groups)
    changing = sorted(road.title() for road, count in records_per_road.items() if count > 1)
    print(f"    {len(records_per_road)} roads, {len(changing)} changing day partway along"
          + (f": {', '.join(changing)}" if changing else ""))
    return roads, decoded, sum(not road["rules"] for road in roads), dropped, vertices_in


def parcel_lookup(polygons, cell=256):
    """A test for whether any of the polygons covers a point (E5 units)."""
    shapes, grid = [], {}
    for polygon in polygons:
        rings = [points for points in map(quantised, polygon) if len(points) >= 3]
        if not rings:
            continue
        xs, ys = [p[0] for p in rings[0]], [p[1] for p in rings[0]]
        shapes.append((min(xs), min(ys), max(xs), max(ys), rings))
        for cx in range(min(xs) // cell, max(xs) // cell + 1):
            for cy in range(min(ys) // cell, max(ys) // cell + 1):
                grid.setdefault((cx, cy), []).append(len(shapes) - 1)

    def covers(x, y):
        return any(shapes[i][0] <= x <= shapes[i][2] and shapes[i][1] <= y <= shapes[i][3] and contains(shapes[i][4], x, y)
                   for i in grid.get((int(x // cell), int(y // cell)), ()))
    return covers


def ring_index(rings):
    """Rings with their bounding boxes. A ring whose box doesn't hold a point can't change whether
    the point is inside (even-odd), so contains_indexed skips it."""
    return [(min(p[0] for p in ring), min(p[1] for p in ring), max(p[0] for p in ring), max(p[1] for p in ring), ring)
            for ring in rings]


def contains_indexed(indexed, x, y):
    return contains([ring for x0, y0, x1, y1, ring in indexed if x0 <= x <= x1 and y0 <= y <= y1], x, y)


def build(council, cache, today):
    print(f"{council['councilId']} ({council['publisher']})")
    valid_until = council.get("valid_until")
    if valid_until:
        until = datetime.date.fromisoformat(valid_until)
        if today > until:
            raise DataChanged(f"{council['councilId']}: its fortnights were read from calendars that ended on {until}. "
                              "Check the council's new calendar, then update the rules and valid_until")
        if (until - today).days <= CALENDAR_WARNING_DAYS:
            print(f"    note: the calendars checked end on {until}; the app offers no dates after that")
    select = council.get("select", lambda props: True)
    raw = {name: [f for f in fetch(url, cache, council.get("outFields", "*"))["features"] if select(f["properties"])]
           for name, url, _ in council["layers"]}
    if "check" in council:
        council["check"](raw)
    disagreements = [dict(place, found=False) for place in council.get("disagreements", [])]
    layers, decoded, vertices_in, vertices_out = [], {}, 0, 0
    for name, _, make_rules in council["layers"]:
        features = raw[name]
        context = council["prepare"](features, today) if "prepare" in council else None
        kind = "roads" if council.get("roads") else "areas"
        if council.get("roads"):
            records, entries, unscheduled, dropped, count = roads_from_features(name, features, make_rules, today, context, council["roads"])
        elif council.get("dissolve"):
            records, entries, unscheduled, dropped, count = areas_by_dissolving(name, features, make_rules, today, context)
        else:
            records, entries, unscheduled, dropped, count = areas_from_features(name, features, make_rules, today, context, disagreements)
        vertices_in += count
        vertices_out += sum(len(ring) for _, absolute in entries for ring in absolute)
        decoded[name] = entries
        print(f"    {name}: {len(records) - unscheduled} {kind} with rules, {unscheduled} kept without dates (left to the person)"
              + (f", {dropped} dropped" if dropped else ""))
        layers.append({"name": name, kind: records})
    for place in disagreements:
        if not place["found"]:
            raise DataChanged(f"{place['place']} is no longer in any area; check the data against the council's calendar")

    for point in council.get("points", []):
        x, y = round(point["lon"] * E5), round(point["lat"] * E5)
        start = datetime.date.fromisoformat(point["from"])
        found = {}
        for entries in decoded.values():
            for area, absolute in entries:
                if contains(absolute, x, y):
                    for r in area["rules"]:
                        interval = 7 if r["frequency"] == "weekly" else 14
                        found[r["bin"]] = (r["frequency"], advance(datetime.date.fromisoformat(r["anchor"]), interval, start).isoformat())
        for bin_type, expected in point["expect"].items():
            if found.get(bin_type) != expected:
                raise DataChanged(f"checked property: {bin_type} is {found.get(bin_type)}, the council said {expected}")
        print(f"    checked property matches the council's information: {', '.join(f'{b} {v[1]}' for b, v in point['expect'].items())}")

    licence, licence_url = council.get("licence", CC_BY)
    document = {
        "format": FORMAT,
        "councilId": council["councilId"],
        "source": {
            "publisher": council["publisher"],
            "datasets": council["datasets"],
            "url": council["url"],
            "licence": licence,
            "licenceURL": licence_url,
            "retrieved": today.isoformat(),
        },
        **({"validUntil": valid_until} if valid_until else {}),
        "layers": layers,
    }
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"collection-areas-{council['councilId']}.json"
    text = json.dumps(document, separators=(",", ":"), ensure_ascii=False)
    path.write_text(text + "\n")
    print(f"    {vertices_in} boundary points simplified to {vertices_out}; {len(text) / 1024:.0f} KB -> {path.relative_to(ROOT)}")
    return {"councilId": council["councilId"], **document["source"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--cache", type=Path)
    parser.add_argument("--today", type=datetime.date.fromisoformat, default=datetime.datetime.now(NZ).date())
    args = parser.parse_args()
    if args.cache:
        args.cache.mkdir(parents=True, exist_ok=True)
    try:
        built = [build(council, args.cache, args.today) for council in COUNCILS]
    except DataChanged as error:
        print(f"STOP: {error}", file=sys.stderr)
        sys.exit(1)
    # The Acknowledgements page lists these without reading the boundary files: one entry per
    # source, naming the councils whose areas came from it.
    sources = []
    for entry in built:
        source = {key: value for key, value in entry.items() if key != "councilId"}
        same = next((s for s in sources if {k: v for k, v in s.items() if k != "councilIds"} == source), None)
        if same:
            same["councilIds"].append(entry["councilId"])
        else:
            sources.append({"councilIds": [entry["councilId"]], **source})
    sources.sort(key=lambda source: source["publisher"])
    manifest = OUT / "collection-area-sources.json"
    manifest.write_text(json.dumps(sources, indent=2, ensure_ascii=False) + "\n")
    print(f"Sources -> {manifest.relative_to(ROOT)}")


if __name__ == "__main__":
    main()

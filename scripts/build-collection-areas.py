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
       scripts/build-collection-areas.py --auckland CONFIG.json [--out DIR] [--today YYYY-MM-DD]
  --cache DIR   keep the raw downloads in DIR and reuse them on the next run
  --today       the build date (default: today in New Zealand). Anchors are written on or after it.
  --auckland    build only Auckland's file, from a file Auckland Council has supplied and the config
                that describes it. Nothing is downloaded. See docs/auckland-data-import.md.
  --out DIR     with --auckland, write to DIR instead of the app's resources

The script stops if a council's data no longer matches what the rules below assume, if a property
checked by hand against the council's own information comes out differently, or if the council
calendar a fortnight was read from has run out. Run it before each release and review the printed
summary and the diff. See docs/collection-area-data.md.

Never point this script at a council's website or address search: only at published open data or,
for Auckland, at a file the council itself has supplied.
"""
import argparse
import codecs
import csv
import datetime
import json
import math
import re
import struct
import sys
import unicodedata
import urllib.parse
import urllib.request
import zipfile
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


# ---------------------------------------------------------------------------------------------
# Auckland Council: a file council supplies, read from disk
#
# Auckland Council publishes no collection-day data, so it is not among the councils above and
# nothing in this section downloads anything. It turns a file council itself has supplied into the
# same kind of area file, in one of two shapes that a JSON config chooses between:
# - "areas": a map of collection areas, as GeoJSON or a zipped shapefile, in WGS84 or NZTM2000;
# - "properties": a row per property (CSV). Each row's address is found in an address-point CSV
#   (LINZ's NZ Addresses) and the properties become stretches of road, which the app matches by
#   street name as it does Gisborne's.
# Council's 2025-26 calendar: rubbish and food scraps weekly, recycling fortnightly in "Week 1" or
# "Week 2", all on one weekday. Council's field names and values are not known yet, so the config
# names the fields and says what every value means, and a value it doesn't list stops the build.
# The config must also give the Monday of a Week 1 (never guessed), the licence, the day council
# supplied the file and the last day its dates are good for. See docs/auckland-data-import.md.


class ConfigError(Exception):
    """The import's config leaves out something it must state, or states something that can't be right."""


AUCKLAND_ID = "auckland-council"
AUCKLAND_PUBLISHER = "Auckland Council"         # the council's name in the app's directory
AUCKLAND_BOUNDS = (174.0, -37.5, 176.0, -35.8)  # a longitude and latitude box around the region, Aotea included
LOCAL_IMPORTS = (AUCKLAND_ID,)                  # area files made from a local file, which build() never writes
MAXIMUM_DATA_AGE_DAYS = 400                     # AddressScheduleService.maximumDataAgeInDays
ROAD_REACH_M = 150.0                            # AddressScheduleService.roadReach
BOUNDARY_MARGIN_M = 30.0                        # AddressScheduleService.boundaryMargin
REPORT_NAME = "auckland-import-report.json"
UNMATCHED_NAME = "auckland-unmatched.csv"
RULE_FIELDS = ("day", "week", "rubbish", "recycling", "foodScraps")
PLACE_FIELDS = ("address", "suburb", "lon", "lat", "easting", "northing")
CONFIG_KEYS = ("kind", "datasets", "url", "licence", "retrieved", "validUntil", "week1Monday", "fields", "values",
               "defaults", "areas", "properties", "points", "notes")

# NZTM2000 (EPSG:2193): a transverse Mercator projection of the GRS80 ellipsoid.
GRS80_A = 6_378_137.0
GRS80_F = 1 / 298.257222101
NZTM_MERIDIAN, NZTM_SCALE, NZTM_EASTING, NZTM_NORTHING = 173.0, 0.9996, 1_600_000.0, 10_000_000.0


def _kruger():
    """The rectifying radius, Krüger's forward and inverse series (to n^4, well under a millimetre)
    and the eccentricity, for GRS80."""
    n = GRS80_F / (2 - GRS80_F)
    n2, n3, n4 = n * n, n ** 3, n ** 4
    radius = GRS80_A / (1 + n) * (1 + n2 / 4 + n4 / 64)
    forward = (n / 2 - 2 * n2 / 3 + 5 * n3 / 16 + 41 * n4 / 180,
               13 * n2 / 48 - 3 * n3 / 5 + 557 * n4 / 1440,
               61 * n3 / 240 - 103 * n4 / 140,
               49561 * n4 / 161280)
    inverse = (n / 2 - 2 * n2 / 3 + 37 * n3 / 96 - n4 / 360,
               n2 / 48 + n3 / 15 - 437 * n4 / 1440,
               17 * n3 / 480 - 37 * n4 / 840,
               4397 * n4 / 161280)
    return radius, forward, inverse, math.sqrt(GRS80_F * (2 - GRS80_F))


KRUGER = _kruger()


def nztm_from_lonlat(lon, lat):
    """NZTM2000 easting and northing, in metres, of a longitude and latitude in degrees."""
    radius, forward, _, e = KRUGER
    sine = math.sin(math.radians(lat))
    t = math.sinh(math.atanh(sine) - e * math.atanh(e * sine))  # the tangent of the conformal latitude
    lam = math.radians(lon - NZTM_MERIDIAN)
    xi, eta = math.atan2(t, math.cos(lam)), math.atanh(math.sin(lam) / math.hypot(1.0, t))
    east = eta + sum(a * math.cos(2 * j * xi) * math.sinh(2 * j * eta) for j, a in enumerate(forward, 1))
    north = xi + sum(a * math.sin(2 * j * xi) * math.cosh(2 * j * eta) for j, a in enumerate(forward, 1))
    return NZTM_EASTING + NZTM_SCALE * radius * east, NZTM_NORTHING + NZTM_SCALE * radius * north


def lonlat_from_nztm(easting, northing):
    """Longitude and latitude, in degrees, of an NZTM2000 easting and northing in metres."""
    radius, _, inverse, e = KRUGER
    xi = (northing - NZTM_NORTHING) / (NZTM_SCALE * radius)
    eta = (easting - NZTM_EASTING) / (NZTM_SCALE * radius)
    xi1 = xi - sum(b * math.sin(2 * j * xi) * math.cosh(2 * j * eta) for j, b in enumerate(inverse, 1))
    eta1 = eta - sum(b * math.cos(2 * j * xi) * math.sinh(2 * j * eta) for j, b in enumerate(inverse, 1))
    conformal = math.sin(xi1) / math.cosh(eta1)  # the sine of the conformal latitude
    isometric = math.atanh(conformal)
    sine = conformal
    for _ in range(12):  # each pass gains more than two decimal places
        sine = math.tanh(isometric + e * math.atanh(e * sine))
    return NZTM_MERIDIAN + math.degrees(math.atan2(math.sinh(eta1), math.cos(xi1))), math.degrees(math.asin(sine))


def crs_kind(name, source):
    """"nztm" or "lonlat" for a coordinate system's name, such as EPSG:2193; None without a name."""
    if not name:
        return None
    text = re.sub(r"[\s_]+", "", str(name)).upper()
    if "2193" in text or "NZTM" in text or "NEWZEALANDTRANSVERSEMERCATOR" in text:
        return "nztm"
    if any(code in text for code in ("4326", "CRS84", "4167", "WGS84", "NZGD2000")):
        return "lonlat"
    raise DataChanged(f"{source}: coordinates are in {name}, which this script can't read. Ask for NZTM2000 or WGS84")


def crs_of_prj(text, source):
    """"nztm" or "lonlat" from a shapefile's .prj (ESRI well-known text)."""
    flat = re.sub(r"\s+", "", text).upper()
    if flat.startswith(("GEOGCS", "GEOGCRS", "GEODCRS", "GEODETICCRS")):
        return "lonlat"

    def parameter(name):
        match = re.search(r'PARAMETER\["%s",([-+0-9.E]+)' % name, flat)
        return float(match.group(1)) if match else None

    found = tuple(parameter(name) for name in ("CENTRAL_MERIDIAN", "SCALE_FACTOR", "FALSE_EASTING", "FALSE_NORTHING"))
    nztm = (NZTM_MERIDIAN, NZTM_SCALE, NZTM_EASTING, NZTM_NORTHING)
    if "TRANSVERSE_MERCATOR" in flat and (found == nztm or (found == (None,) * 4 and "NEW_ZEALAND_TRANSVERSE_MERCATOR" in flat)):
        return "nztm"
    raise DataChanged(f"{source}: its .prj is neither NZTM2000 nor longitude and latitude ({text.strip()[:80]}...). "
                      "Ask for NZTM2000 or WGS84")


def guessed_crs(features, source):
    """NZTM eastings and northings are in the millions, so they can't be mistaken for degrees."""
    for feature in features:
        for ring in rings_of(feature.get("geometry")):
            x, y = ring[0][0], ring[0][1]
            if abs(x) <= 180 and abs(y) <= 90:
                return "lonlat"
            if 800_000 <= x <= 2_400_000 and 4_500_000 <= y <= 6_500_000:
                return "nztm"
            raise DataChanged(f"{source}: coordinates like ({x}, {y}) are neither NZTM2000 nor longitude and latitude")
    raise DataChanged(f"{source}: no areas in the file")


def shapefile_shapes(data, source):
    """Each record's rings, as lists of (x, y), from the bytes of a polygon .shp."""
    if len(data) < 100 or struct.unpack(">i", data[:4])[0] != 9994:
        raise DataChanged(f"{source}: the .shp is not a shapefile")
    kinds = {5: "polygons", 15: "polygons", 25: "polygons"}
    if struct.unpack("<i", data[32:36])[0] not in kinds:
        raise DataChanged(f"{source}: the shapefile holds shape type {struct.unpack('<i', data[32:36])[0]}, not polygons")
    shapes, offset = [], 100
    while offset + 8 <= len(data):
        length = 2 * struct.unpack(">i", data[offset + 4:offset + 8])[0]  # the header counts 16-bit words
        content = data[offset + 8:offset + 8 + length]
        offset += 8 + length
        if len(content) < max(length, 4):
            raise DataChanged(f"{source}: the .shp ends partway through record {len(shapes) + 1}")
        kind = struct.unpack("<i", content[:4])[0]
        if kind == 0:  # a record with no shape
            shapes.append([])
            continue
        if kind not in kinds:
            raise DataChanged(f"{source}: record {len(shapes) + 1} is shape type {kind}, not a polygon")
        part_count, point_count = struct.unpack("<ii", content[36:44])
        starts = struct.unpack(f"<{part_count}i", content[44:44 + 4 * part_count])
        first = 44 + 4 * part_count
        flat = struct.unpack(f"<{2 * point_count}d", content[first:first + 16 * point_count])
        points = list(zip(flat[0::2], flat[1::2]))
        shapes.append([points[a:b] for a, b in zip(starts, starts[1:] + (point_count,))])
    return shapes


def polygons_from_rings(rings):
    """A shapefile record's rings as GeoJSON polygons (an outline, then its holes). A shapefile runs
    outlines clockwise and holes anticlockwise; a hole goes to the smallest outline around it."""
    rings = [[[x, y] for x, y in ring] for ring in rings if len(ring) >= 4]
    areas = [twice_area(ring) for ring in rings]
    outlines = [i for i, area in enumerate(areas) if area < 0] or list(range(len(rings)))
    polygons = {i: [rings[i]] for i in outlines}
    for i, ring in enumerate(rings):
        if i in polygons:
            continue
        around = [o for o in outlines if contains([rings[o]], ring[0][0], ring[0][1])]
        if around:
            polygons[min(around, key=lambda o: abs(areas[o]))].append(ring)
        else:  # not inside anything: an outline drawn the other way round
            polygons[i] = [ring]
    return [polygons[i] for i in sorted(polygons)]


def dbf_records(data, encoding, source):
    """A .dbf's records as dicts (None for a deleted record): text stripped, whole numbers as int."""
    if len(data) < 33:
        raise DataChanged(f"{source}: the .dbf is empty")
    count, header_length, record_length = struct.unpack("<IHH", data[4:12])
    fields, offset = [], 32
    while offset + 32 <= header_length and data[offset] != 0x0D:
        name = data[offset:offset + 11].split(b"\x00", 1)[0].decode("ascii", "replace").strip()
        fields.append((name, chr(data[offset + 11]), data[offset + 16]))
        offset += 32

    def value(raw, kind):
        if kind in "NF":
            number = raw.decode("ascii", "replace").strip()
            if not number or set(number) <= {"*"}:
                return None
            try:
                return int(number)
            except ValueError:
                try:
                    return float(number)
                except ValueError:
                    return number
        if kind == "L":
            return {b"Y": True, b"T": True, b"N": False, b"F": False}.get(raw.upper())
        try:
            decoded = raw.decode(encoding)
        except UnicodeDecodeError:
            decoded = raw.decode("latin-1")
        return decoded.replace("\x00", " ").strip()

    records = []
    for index in range(count):
        row = data[header_length + index * record_length:header_length + (index + 1) * record_length]
        if len(row) < record_length:
            raise DataChanged(f"{source}: the .dbf ends partway through record {index + 1}")
        position, record = 1, {}
        for name, kind, length in fields:
            record[name] = value(row[position:position + length], kind)
            position += length
        records.append(None if row[:1] == b"*" else record)
    return records


def dbf_encoding(codepage):
    """The text encoding a shapefile's .cpg names (UTF-8 without one)."""
    name = (codepage or b"").decode("ascii", "replace").strip().lower()
    for candidate in (name, "cp" + name):
        try:
            return codecs.lookup(candidate).name
        except LookupError:
            continue
    return "utf-8"


def shapefile_features(path):
    """The features of a zipped shapefile and, from its .prj, their coordinate system (or None)."""
    try:
        archive = zipfile.ZipFile(path)
    except zipfile.BadZipFile:
        raise DataChanged(f"{path.name} is not a zip file; zip the shapefile's .shp, .dbf and .prj together") from None
    with archive:
        names = [name for name in archive.namelist() if not name.startswith("__MACOSX/") and not name.endswith("/")]
        shapes = [name for name in names if name.lower().endswith(".shp")]
        if len(shapes) != 1:
            raise DataChanged(f"{path.name}: expected one .shp file inside, found {len(shapes)}")
        stem = shapes[0][:-4].lower()

        def member(extension):
            return next((archive.read(name) for name in names if name.lower() == stem + extension), None)

        table, projection, codepage = member(".dbf"), member(".prj"), member(".cpg")
        if table is None:
            raise DataChanged(f"{path.name}: no .dbf beside the .shp, so the areas have no collection days")
        geometry = shapefile_shapes(archive.read(shapes[0]), path.name)
    records = dbf_records(table, dbf_encoding(codepage), path.name)
    if len(records) != len(geometry):
        raise DataChanged(f"{path.name}: {len(geometry)} shapes but {len(records)} rows of fields")
    features = [{"type": "Feature", "properties": record,
                 "geometry": {"type": "MultiPolygon", "coordinates": polygons_from_rings(rings)}}
                for record, rings in zip(records, geometry) if record is not None]
    return features, crs_of_prj(projection.decode("utf-8", "replace"), path.name) if projection else None


def geojson_features(path):
    """A GeoJSON file's features and the coordinate system its `crs` names (or None)."""
    try:
        data = json.loads(path.read_text(encoding="utf-8-sig"))
    except ValueError as error:
        raise DataChanged(f"{path.name} is not JSON: {error}") from None
    if not isinstance(data, dict) or data.get("type") != "FeatureCollection" or not isinstance(data.get("features"), list):
        raise DataChanged(f"{path.name} is not a GeoJSON FeatureCollection")
    features = [{"type": "Feature", "properties": feature.get("properties") or {}, "geometry": feature.get("geometry")}
                for feature in data["features"]]
    name = ((data.get("crs") or {}).get("properties") or {}).get("name")
    return features, crs_kind(name, path.name)


def local_features(path, declared):
    """A local area file's features with their shapes in longitude and latitude. Every shape must
    lie in the Auckland region, which catches a wrong projection or swapped axes."""
    if not path.exists():
        raise ConfigError(f"{path} is not there")
    if path.suffix.lower() == ".zip":
        features, kind = shapefile_features(path)
    elif path.suffix.lower() in (".geojson", ".json"):
        features, kind = geojson_features(path)
    else:
        raise ConfigError(f"{path.name}: expected a .geojson file or a zipped shapefile (.zip)")
    kind = crs_kind(declared, "the config's areas.crs") or kind or guessed_crs(features, path.name)
    west, south, east, north = AUCKLAND_BOUNDS
    for feature in features:
        polygons = []
        for polygon in polygons_of(feature.get("geometry")):
            rings = []
            for ring in polygon:
                points = [list(lonlat_from_nztm(p[0], p[1])) if kind == "nztm" else [float(p[0]), float(p[1])] for p in ring]
                outside = next((p for p in points if not (west <= p[0] <= east and south <= p[1] <= north)), None)
                if outside:
                    raise DataChanged(f"{path.name}: a shape reaches ({outside[0]:.4f}, {outside[1]:.4f}), outside the Auckland "
                                      f"region. Its coordinates were read as {'NZTM2000' if kind == 'nztm' else 'longitude and latitude'}; "
                                      "check the projection, or set areas.crs in the config")
                rings.append(points)
            polygons.append(rings)
        feature["geometry"] = {"type": "MultiPolygon", "coordinates": polygons}
    return features


# Road names. The app matches a street to a road by CollectionAreaMap.roadKey in
# AddressScheduleService.swift; road_key must give the same key for the same name, and street_in
# is its street(in:). The tests hold both to the app's own examples.

ROAD_TYPES = {
    "AV": "AVENUE", "AVE": "AVENUE", "BLVD": "BOULEVARD", "CCT": "CIRCUIT", "CL": "CLOSE", "CR": "CRESCENT",
    "CRES": "CRESCENT", "CRT": "COURT", "CT": "COURT", "DR": "DRIVE", "ESP": "ESPLANADE", "GDNS": "GARDENS",
    "GLN": "GLEN", "GR": "GROVE", "GRN": "GREEN", "GRV": "GROVE", "HTS": "HEIGHTS", "HWY": "HIGHWAY",
    "LN": "LANE", "MWY": "MOTORWAY", "PDE": "PARADE", "PK": "PARK", "PKWY": "PARKWAY", "PL": "PLACE",
    "PROM": "PROMENADE", "QY": "QUAY", "RD": "ROAD", "RDG": "RIDGE", "SQ": "SQUARE", "ST": "STREET",
    "TCE": "TERRACE", "TRK": "TRACK", "VW": "VIEW", "WY": "WAY",
}
ROAD_TYPE_NAMES = set(ROAD_TYPES.values())
DIRECTIONS = {"N": "NORTH", "S": "SOUTH", "E": "EAST", "W": "WEST"}
UNIT_WORDS = ("APARTMENT", "APT", "FLAT", "LEVEL", "OFFICE", "ROOM", "SHOP", "STUDIO", "SUITE", "TOWNHOUSE", "UNIT", "VILLA")
HOUSE_NUMBER = re.compile(r"(?:([0-9A-Z]+)/)?([0-9]+[A-Z]?)(?:-[0-9]+[A-Z]?)?")


def folded(text):
    """Capitals without accents or apostrophes."""
    plain = "".join(c for c in unicodedata.normalize("NFD", text) if not unicodedata.combining(c))
    return plain.upper().replace("'", "").replace("’", "")


def road_key(name):
    words = re.findall(r"[^\W_]+", folded(name))
    if len(words) < 2:
        return " ".join(words)
    type_index = len(words) - 1
    last = words[type_index]
    direction = DIRECTIONS.get(last) or (last if last in DIRECTIONS.values() else None)
    if len(words) >= 3 and direction and (words[type_index - 1] in ROAD_TYPES or words[type_index - 1] in ROAD_TYPE_NAMES):
        words[type_index] = direction
        type_index -= 1
    words[type_index] = ROAD_TYPES.get(words[type_index], words[type_index])
    return " ".join(words)


def street_in(address):
    parts = [part for part in (address or "").split(",") if part]
    words = parts[0].split() if parts else []
    while words and any(character.isnumeric() for character in words[0]):
        words.pop(0)
    return " ".join(words) or None


def suburb_key(parts):
    """The suburb among the parts of an address after its street: the first that is not the city,
    the country or a postcode. "Mt" and "St" are spelt one way so two sources agree."""
    for part in parts:
        words = [word for word in part.split() if not re.fullmatch(r"[0-9]{4}", word)]
        if len(words) > 1 and words[-1] == "AUCKLAND" and words[-2] not in ("WEST", "SOUTH", "EAST", "NORTH", "CENTRAL"):
            words.pop()
        if not words or words in (["AUCKLAND"], ["NEW", "ZEALAND"], ["NZ"]):
            continue
        words = ["MOUNT" if word == "MT" else word for word in words]
        if words[0] == "ST":
            words[0] = "SAINT"
        return " ".join(words)
    return None


def address_parts(text, road=None):
    """An address such as "2/14 Valley Rd, Mt Eden, Auckland 1024" as its unit, its house number and
    its readings: (road key, suburb) pairs. None without a house number and a street. An address
    written with commas has one reading. Without commas the street can't be told from the suburb
    for sure, so each place the street might end is a reading, the longest street first. `road` is
    the road's name where the data has a field for it."""
    parts = [" ".join(re.sub(r"[^0-9A-Z/ -]", " ", part).split()) for part in folded(text or "").split(",")]
    parts = [part for part in parts if part]
    if not parts:
        return None
    words, unit = parts[0].split(), None
    if len(words) >= 2 and words[0] in UNIT_WORDS:
        if len(words) == 2 and len(parts) > 1:  # "Flat 2, 14 Valley Road"
            unit, parts = words[1], parts[1:]
            words = parts[0].split()
        elif "/" in words[1]:  # "Unit 2/14 Valley Road"
            words = words[1:]
        elif len(words) >= 3:  # "Unit 2 14 Valley Road"
            unit, words = words[1], words[2:]
    match = HOUSE_NUMBER.fullmatch(words[0])
    if not match or len(words) < 2:
        return None
    unit, number, name = match.group(1) or unit, match.group(2), words[1:]
    if road:
        return unit, number, [(road_key(road), suburb_key(parts[1:]))]
    if len(parts) > 1:
        return unit, number, [(road_key(" ".join(name)), suburb_key(parts[1:]))]
    readings = [(road_key(" ".join(name)), None)]
    for end in range(len(name) - 1, 0, -1):
        word, before = name[end - 1], name[end - 2] if end > 1 else None
        is_type = word in ROAD_TYPES or word in ROAD_TYPE_NAMES
        is_direction = (word in DIRECTIONS or word in DIRECTIONS.values()) and (before in ROAD_TYPES or before in ROAD_TYPE_NAMES)
        if end > 1 and (is_type or is_direction):
            readings.append((road_key(" ".join(name[:end])), suburb_key([" ".join(name[end:])])))
    return unit, number, readings


def metres_per_unit(latitude):
    """Metres in one stored unit of longitude and of latitude near a latitude, as the app counts them."""
    return 111_320.0 * math.cos(math.radians(latitude)) / E5, 110_540.0 / E5


def metres_to_lines(x, y, lines, kx, ky):
    """Metres from a point to the nearest point on any of the lines, all in stored units
    (CollectionAreaMap.distance)."""
    best = math.inf
    for line in lines:
        px, py = (line[0][0] - x) * kx, (line[0][1] - y) * ky
        if len(line) == 1:
            best = min(best, math.hypot(px, py))
        for vx, vy in line[1:]:
            cx, cy = (vx - x) * kx, (vy - y) * ky
            ex, ey = cx - px, cy - py
            length2 = ex * ex + ey * ey
            t = min(1.0, max(0.0, -(px * ex + py * ey) / length2)) if length2 > 0 else 0.0
            best = min(best, math.hypot(px + ex * t, py + ey * t))
            px, py = cx, cy
    return best


def rule_set(record):
    return frozenset((r["bin"], r["frequency"], r["anchor"]) for r in record["rules"])


def match_road(decoded, lon, lat, street):
    """CollectionAreaMap.matchRoad, to check a build the way the app will read it: the rules of the
    nearest stretch of the address's own street within reach, and whether a stretch with other
    rules is nearly as close. None without a street, or with no stretch of that street in reach.
    `decoded` is [(road record, its lines in stored units)]."""
    if not street:
        return None
    key, x, y = road_key(street), lon * E5, lat * E5
    kx, ky = metres_per_unit(lat)
    candidates = []
    for record, lines in decoded:
        x0, y0, x1, y1 = record["bbox"]
        if (road_key(record["road"]) == key and x0 - ROAD_REACH_M / kx <= x <= x1 + ROAD_REACH_M / kx
                and y0 - ROAD_REACH_M / ky <= y <= y1 + ROAD_REACH_M / ky):
            distance = metres_to_lines(x, y, lines, kx, ky)
            if distance <= ROAD_REACH_M:
                candidates.append((distance, record))
    if not candidates:
        return None
    nearest, chosen = min(candidates, key=lambda candidate: candidate[0])
    uncertain = any(rule_set(record) != rule_set(chosen) and distance <= nearest + BOUNDARY_MARGIN_M
                    for distance, record in candidates)
    return chosen["rules"], uncertain


def auckland_config(path):
    """The config, checked. Whatever the build would otherwise have to guess is required."""
    path = Path(path)
    try:
        raw = json.loads(path.read_text(encoding="utf-8-sig"))
    except OSError as error:
        raise ConfigError(f"can't read the config {path}: {error}") from None
    except ValueError as error:
        raise ConfigError(f"the config {path} is not JSON: {error}") from None
    if not isinstance(raw, dict):
        raise ConfigError(f"the config {path} must be a JSON object")
    unknown = sorted(set(raw) - set(CONFIG_KEYS))
    if unknown:
        raise ConfigError(f"the config has keys this script doesn't know: {', '.join(unknown)}")
    base = path.resolve().parent

    def text(holder, key, label, why):
        value = holder.get(key) if isinstance(holder, dict) else None
        if not isinstance(value, str) or not value.strip():
            raise ConfigError(f"the config must give {label}: {why}")
        return value.strip()

    def day(key, why):
        value = text(raw, key, key, why)
        try:
            return datetime.date.fromisoformat(value)
        except ValueError:
            raise ConfigError(f"the config's {key} ({value!r}) is not a date like 2027-01-31") from None

    def link(value, label):
        parsed = urllib.parse.urlparse(value)
        if parsed.scheme not in ("http", "https") or not parsed.netloc:
            raise ConfigError(f"the config's {label} ({value!r}) must be a web address; the Acknowledgements page links to it")
        return value

    def table(holder, key, label):
        value = holder.get(key, {})
        if not isinstance(value, dict):
            raise ConfigError(f"the config's {label} must be an object")
        return value

    def number(holder, key, label, default, low, high):
        value = holder.get(key, default)
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not low <= value <= high:
            raise ConfigError(f"the config's {label} must be a number from {low} to {high}")
        return float(value)

    kind = raw.get("kind")
    if kind not in ("areas", "properties"):
        raise ConfigError('the config must give kind: "areas" (a map of collection areas) or "properties" (a row per property)')
    datasets = raw.get("datasets")
    if not isinstance(datasets, list) or not datasets or not all(isinstance(name, str) and name.strip() for name in datasets):
        raise ConfigError("the config must give datasets: council's names for the data, for the Acknowledgements page")
    url = link(text(raw, "url", "url", "where the data, or council's release of it, can be seen"), "url")
    licence = (text(raw.get("licence"), "name", "licence.name",
                    "the reuse terms council stated, such as CC BY 4.0. Without them the data can't ship in the app"),
               link(text(raw.get("licence"), "url", "licence.url", "where those terms can be read"), "licence.url"))
    retrieved = day("retrieved", "the day council supplied the file")
    valid_until = day("validUntil", "the last day council's data and calendar are good for. The app offers no dates after it")

    fields, defaults = dict(table(raw, "fields", "fields")), dict(table(raw, "defaults", "defaults"))
    unknown = sorted(set(fields) - set(RULE_FIELDS) - set(PLACE_FIELDS))
    if unknown:
        raise ConfigError(f"the config's fields has keys this script doesn't know: {', '.join(unknown)}")
    if "day" not in fields:
        raise ConfigError("the config must give fields.day: the field holding the collection weekday")

    def meaning(name, value):
        if name == "day":
            if value is None:
                return None
            if isinstance(value, str) and weekday_index(value) is not None:
                return weekday_index(value)
            raise ConfigError(f"the config's values.day maps to {value!r}; use a weekday name, or null where there is no collection")
        if name == "week":
            if value is None or value == "weekly" or (type(value) is int and value in (1, 2)):
                return value
            raise ConfigError(f'the config\'s values.week maps to {value!r}; use 1, 2, "weekly", or null to leave recycling to the person')
        if isinstance(value, bool):
            return value
        raise ConfigError(f"the config's values.{name} maps to {value!r}; use true or false")

    values = {}
    for name in RULE_FIELDS:
        if name not in fields:
            continue
        if not isinstance(fields[name], str) or not fields[name]:
            raise ConfigError(f"the config's fields.{name} must be a field name")
        given = table(raw, "values", "values").get(name)
        if not isinstance(given, dict) or not given:
            raise ConfigError(f"the config must give values.{name}: what each value of the field {fields[name]!r} means")
        values[name] = {}
        for value, meant in given.items():
            key = value.strip().casefold()
            if key in values[name]:
                raise ConfigError(f"the config's values.{name} lists {value!r} twice")
            values[name][key] = meaning(name, meant)

    unknown = sorted(set(defaults) - {"rubbish", "recycling", "foodScraps"})
    if unknown or not all(isinstance(value, bool) for value in defaults.values()):
        raise ConfigError("the config's defaults may only set rubbish, recycling and foodScraps to true or false")
    week1 = None
    if "week" in fields:
        if any(week in (1, 2) for week in values["week"].values()):
            week1 = day("week1Monday", 'the Monday of any recycling "Week 1", from council. It is never guessed')
            if week1.weekday() != 0:
                raise ConfigError(f"the config's week1Monday ({week1}) is a {week1:%A}, not a Monday")
    elif defaults.get("recycling") is not False:
        raise ConfigError("the config must give fields.week (the field holding the recycling week), or set "
                          "defaults.recycling to false to leave recycling to the person")
    if "foodScraps" not in fields and "foodScraps" not in defaults:
        raise ConfigError("the config must give fields.foodScraps, or defaults.foodScraps (true or false) when the data "
                          "doesn't say which properties have a food scraps bin")
    defaults = {"rubbish": True, "recycling": True, **defaults}

    spec = raw.get(kind)
    if not isinstance(spec, dict):
        raise ConfigError(f"the config must give {kind}: where council's file is")
    result = {"base": base, "kind": kind, "datasets": [name.strip() for name in datasets], "url": url, "licence": licence,
              "retrieved": retrieved, "validUntil": valid_until, "week1": week1, "fields": fields, "values": values,
              "defaults": defaults, "points": []}
    source = base / text(spec, "path", f"{kind}.path", "council's file, relative to the config")
    if kind == "areas":
        if set(fields) & set(PLACE_FIELDS):
            raise ConfigError("fields.address and the other place fields only apply to kind \"properties\"")
        if not isinstance(spec.get("dissolve", False), bool):
            raise ConfigError("the config's areas.dissolve must be true or false")
        try:
            crs_kind(spec.get("crs"), "the config's areas.crs")
        except DataChanged as error:
            raise ConfigError(str(error)) from None
        result["areas"] = {"path": source, "crs": spec.get("crs"), "dissolve": spec.get("dissolve", False)}
    else:
        address = fields.get("address")
        address = [address] if isinstance(address, str) else address
        if not isinstance(address, list) or not address or not all(isinstance(name, str) and name for name in address):
            raise ConfigError("the config must give fields.address: the field (or list of fields) holding each property's address")
        fields["address"] = address
        if not all(isinstance(fields[name], str) and fields[name] for name in PLACE_FIELDS[1:] if name in fields):
            raise ConfigError("the config's fields.suburb and its coordinate fields must each be one field name")
        own = [pair for pair in (("lon", "lat"), ("easting", "northing")) if pair[0] in fields or pair[1] in fields]
        if len(own) > 1 or any((pair[0] in fields) != (pair[1] in fields) for pair in own):
            raise ConfigError("give fields.lon with fields.lat, or fields.easting with fields.northing, not a mix")
        addresses = None
        if not own:
            given = spec.get("addresses")
            if not isinstance(given, dict):
                raise ConfigError("the config must give properties.addresses (an address-point CSV such as LINZ's NZ Addresses), "
                                  "or fields.lon and fields.lat when council's rows carry their own coordinates")
            names = {"address": "full_address", "road": "full_road_name", "lon": "gd2000_xcoord", "lat": "gd2000_ycoord",
                     **table(given, "fields", "properties.addresses.fields")}
            where = table(given, "where", "properties.addresses.where")
            if set(names) != {"address", "road", "lon", "lat"} or not all(isinstance(v, str) and v for v in [*names.values(), *where.values()]):
                raise ConfigError("properties.addresses.fields names the address, road, lon and lat columns; where maps columns to the text they must hold")
            addresses = {"path": base / text(given, "path", "properties.addresses.path", "the address-point CSV, relative to the config"),
                         "fields": names, "where": dict(where), "encoding": given.get("encoding", "utf-8-sig")}
        result["properties"] = {
            "path": source, "encoding": spec.get("encoding", "utf-8-sig"), "addresses": addresses,
            "minimumMatched": number(spec, "minimumMatched", "properties.minimumMatched", 0.95, 0.5, 1),
            "maxGapMetres": number(spec, "maxGapMetres", "properties.maxGapMetres", 200, 20, 1000),
            "simplifyMetres": number(spec, "simplifyMetres", "properties.simplifyMetres", 5, 0, 15),
        }

    points = raw.get("points", [])
    if not isinstance(points, list):
        raise ConfigError("the config's points must be a list")
    for point in points:
        try:
            checked = {"lon": float(point["lon"]), "lat": float(point["lat"]),
                       "from": datetime.date.fromisoformat(point["from"]),
                       "expect": {bin_type: [str(expected[0]), datetime.date.fromisoformat(expected[1]).isoformat()]
                                  for bin_type, expected in point["expect"].items()},
                       "address": point.get("address")}
        except (KeyError, TypeError, ValueError, IndexError):
            raise ConfigError(f"a checked point needs lon, lat, from (a date) and expect ({{bin: [frequency, date]}}): {point!r}") from None
        if not checked["expect"] or (kind == "properties" and not isinstance(checked["address"], str)):
            raise ConfigError(f"a checked point needs something to expect, and for properties its address as the app writes it: {point!r}")
        result["points"].append(checked)
    return result


def auckland_rules(config, seen):
    """The rules for one area's or property's fields, as the councils above have: rubbish weekly,
    recycling in its week, food scraps weekly where the property has them, all on its weekday.
    `seen` counts each combination for the summary."""
    fields, values, defaults, week1 = config["fields"], config["values"], config["defaults"], config["week1"]

    def meaning(name, props):
        field = fields[name]
        if field not in props:
            raise DataChanged(f"Auckland: the data has no field {field!r} (the config's fields.{name}). It has: {', '.join(sorted(map(str, props)))}")
        value = props[field]
        if isinstance(value, float) and value.is_integer():
            value = int(value)
        text = "" if value is None else str(value).strip()
        if text.casefold() not in values[name]:
            raise DataChanged(f"Auckland: the field {field!r} has the value {text!r}, which the config's values.{name} doesn't "
                              "explain. Find out from council what it means, then add it")
        return values[name][text.casefold()]

    def has(name, props):
        return meaning(name, props) if name in fields else defaults[name]

    def rules(props, today):
        weekday = meaning("day", props)
        if weekday is None:
            seen["no collection day"] += 1
            return []
        first, result, label = next_on_or_after(today, weekday), [], [WEEKDAYS[weekday].title()]
        if has("rubbish", props):
            result.append(rule("rubbish", "weekly", first, today))
            label.append("rubbish")
        if has("recycling", props):
            week = meaning("week", props) if "week" in fields else None
            if week == "weekly":
                result.append(rule("recycling", "weekly", first, today))
                label.append("recycling weekly")
            elif week in (1, 2):
                monday = week1 + datetime.timedelta(days=7 * (week - 1))
                result.append(rule("recycling", "fortnightly", in_week(monday, weekday), today))
                label.append(f"recycling week {week}")
        if has("foodScraps", props):
            result.append(rule("foodScraps", "weekly", first, today))
            label.append("food scraps")
        seen[", ".join(label)] += 1
        return result
    return rules


def csv_rows(path, encoding, columns):
    """A CSV's rows as dicts, once it is known to have the columns the config names."""
    if not path.exists():
        raise ConfigError(f"{path} is not there")
    csv.field_size_limit(1 << 30)
    try:
        with open(path, newline="", encoding=encoding) as handle:
            reader = csv.DictReader(handle)
            header = [(name or "").strip() for name in reader.fieldnames or []]
            reader.fieldnames = header
            missing = sorted(set(columns) - set(header))
            if missing:
                raise DataChanged(f"{path.name} has no column {', '.join(map(repr, missing))} (named in the config). It has: {', '.join(header)}")
            for row in reader:
                yield {name: (value or "") if isinstance(value, str) or value is None else "" for name, value in row.items() if name is not None}
    except UnicodeDecodeError:
        raise DataChanged(f"{path.name} is not {encoding} text; save it as CSV UTF-8, or set its encoding in the config (cp1252 for Excel's plain CSV)") from None


def address_index(spec):
    """Address points in the Auckland region by (house number, road key), each (unit, suburb, x, y,
    road name) with x and y in stored units, and counts of the rows left out."""
    fields, where = spec["fields"], spec["where"]
    west, south, east, north = AUCKLAND_BOUNDS
    index, counts = {}, Counter()
    for row in csv_rows(spec["path"], spec["encoding"], set(fields.values()) | set(where)):
        if any(row[column].strip() != value for column, value in where.items()):
            counts["filtered out"] += 1
            continue
        try:
            lon, lat = float(row[fields["lon"]]), float(row[fields["lat"]])
        except ValueError:
            counts["without coordinates"] += 1
            continue
        if not (west <= lon <= east and south <= lat <= north):
            counts["outside the region"] += 1
            continue
        road = " ".join(row[fields["road"]].upper().split())
        parts = address_parts(row[fields["address"]], road=road or None)
        if parts is None:
            counts["without a house number"] += 1
            continue
        unit, number, readings = parts
        key, suburb = readings[0]
        # Hundreds of thousands of points share a few thousand road and suburb names.
        index.setdefault((number, sys.intern(key)), []).append(
            (unit, suburb and sys.intern(suburb), round(lon * E5), round(lat * E5), sys.intern(road or key)))
        counts["points"] += 1
    if not index:
        raise DataChanged(f"{spec['path'].name}: no address points in the Auckland region; check the file and the config's column names")
    return index, counts


def locate(parts, index, same_site_m=150.0):
    """The address point for an address's parts, as (x, y, road name), or the reason it has none.
    A reading whose suburb agrees with the address points wins. Otherwise the address must be in
    one place only: the same house number and road in two suburbs is no match. A unit takes its own
    point, or its building's."""
    unit, number, readings = parts
    reason = "no address point with this house number and road"
    for needs_suburb in (True, False):
        for road, suburb in readings:
            pool = index.get((number, road))
            if not pool:
                continue
            in_suburb = [entry for entry in pool if suburb and entry[1] == suburb]
            if needs_suburb and not in_suburb:
                continue
            pool = in_suburb or pool
            if unit and any(entry[0] == unit for entry in pool):
                pool = [entry for entry in pool if entry[0] == unit]
            elif not unit and any(entry[0] is None for entry in pool):
                pool = [entry for entry in pool if entry[0] is None]
            xs, ys = [entry[2] for entry in pool], [entry[3] for entry in pool]
            kx, ky = metres_per_unit(sum(ys) / len(ys) / E5)
            if math.hypot((max(xs) - min(xs)) * kx, (max(ys) - min(ys)) * ky) <= same_site_m:
                x, y, road_name = min((entry[2], entry[3], entry[4]) for entry in pool)
                return x, y, road_name
            reason = "this house number and road are in more than one place, and the suburb doesn't settle which"
    return reason


def stretches(points, max_gap_m):
    """Joins a road's address points (stored units) into paths along it. Each point is linked to its
    neighbours by the shortest links that connect everything within `max_gap_m` (a minimum spanning
    tree), so no link is longer than the gap, and places further apart, such as two streets of one
    name in different suburbs, stay separate. Returns the paths; a point on its own is a path of one."""
    points = sorted(set(points))
    if not points:
        return []
    kx, ky = metres_per_unit(sum(y for _, y in points) / len(points) / E5)
    cell_x, cell_y = max_gap_m / kx, max_gap_m / ky
    grid = {}
    for index, (x, y) in enumerate(points):
        grid.setdefault((int(x // cell_x), int(y // cell_y)), []).append(index)
    links = []
    for index, (x, y) in enumerate(points):
        cx, cy = int(x // cell_x), int(y // cell_y)
        for gx in (cx - 1, cx, cx + 1):
            for gy in (cy - 1, cy, cy + 1):
                for other in grid.get((gx, gy), ()):
                    if other > index:
                        distance2 = ((points[other][0] - x) * kx) ** 2 + ((points[other][1] - y) * ky) ** 2
                        if distance2 <= max_gap_m ** 2:
                            links.append((distance2, index, other))
    links.sort()
    group = list(range(len(points)))

    def find(index):
        while group[index] != index:
            group[index] = group[group[index]]
            index = group[index]
        return index

    neighbours = [set() for _ in points]
    for _, a, b in links:
        root_a, root_b = find(a), find(b)
        if root_a != root_b:
            group[root_a] = root_b
            neighbours[a].add(b)
            neighbours[b].add(a)
    degree = [len(linked) for linked in neighbours]
    paths = []
    # Start from the ends, so a street comes out as a few long paths and not many short ones.
    for start in sorted(range(len(points)), key=lambda index: (degree[index] != 1, index)):
        if degree[start] == 0:
            paths.append([points[start]])
        while neighbours[start]:
            path, current = [start], start
            while neighbours[current]:
                following = min(neighbours[current])
                neighbours[current].discard(following)
                neighbours[following].discard(current)
                path.append(following)
                current = following
            paths.append([points[index] for index in path])
    return paths


def road_records(name, groups, max_gap_m, tolerance_m):
    """One record per road and rules, as roads_from_features writes them, from address points.
    `groups` maps (road key, rules as JSON) to (rules, a Counter of the road's spellings, a set of
    points in stored units). Every point must end up beside a stretch of its own record."""
    roads, decoded, counts = [], [], Counter()
    for index, key in enumerate(sorted(groups)):
        rules, spellings, points = groups[key]
        road = min(spellings, key=lambda spelling: (-spellings[spelling], spelling))
        kx, ky = metres_per_unit(sum(y for _, y in points) / len(points) / E5)
        encoded, absolute = [], []
        for path in stretches(points, max_gap_m):
            if len(path) == 1:  # a property on its own: a metre of road at its point
                line = [(path[0][0] / E5, path[0][1] / E5), ((path[0][0] + 1) / E5, path[0][1] / E5)]
                counts["properties on their own"] += 1
            else:
                line = simplify([(x / E5, y / E5) for x, y in path], tolerance_m, closed=False)
            flat, kept = encode_line(line)
            furthest = max(metres_to_lines(x, y, [kept], kx, ky) for x, y in path)
            if furthest > tolerance_m + 0.5:
                raise DataChanged(f"Auckland: a property on {road.title()} is {furthest:.0f} m from its own stretch of road after simplifying")
            encoded.append(flat)
            absolute.append(kept)
        xs = [p[0] for line in absolute for p in line]
        ys = [p[1] for line in absolute for p in line]
        record = {"id": f"{name}-{index}", "road": road, "rules": rules, "bbox": [min(xs), min(ys), max(xs), max(ys)], "lines": encoded}
        roads.append(record)
        decoded.append((record, absolute))
        counts["points"] += len(points)
        counts["stretches"] += len(encoded)
        counts["vertices"] += len(xs)
    return roads, decoded, counts


def auckland_areas(config, make_rules, today):
    """The layer for a map of collection areas, its decoded areas, and counts for the report."""
    spec = config["areas"]
    features = local_features(spec["path"], spec["crs"])
    if spec["dissolve"]:
        records, entries, unscheduled, dropped, vertices_in = areas_by_dissolving("collection", features, make_rules, today, None)
    else:
        records, entries, unscheduled, dropped, vertices_in = areas_from_features("collection", features, make_rules, today, None, [])
    vertices_out = sum(len(ring) for _, absolute in entries for ring in absolute)
    print(f"    collection: {len(records) - unscheduled} areas with rules, {unscheduled} kept without dates (left to the person)"
          + (f", {dropped} dropped" if dropped else ""))
    counts = {"features": len(features), "areas": len(records), "withoutDates": unscheduled, "dropped": dropped,
              "pointsIn": vertices_in, "pointsOut": vertices_out}
    return {"name": "collection", "areas": records}, entries, counts


def auckland_roads(config, make_rules, today, report_dir):
    """The layer of road stretches for a row per property, its decoded roads, and counts for the
    report. Rows whose address has no address point go to a file beside the report; too many stop
    the build."""
    spec, fields = config["properties"], config["fields"]
    own = next((pair for pair in (("lon", "lat"), ("easting", "northing")) if pair[0] in fields), None)
    index, index_counts = address_index(spec["addresses"]) if not own else ({}, Counter())
    columns = {name for key, value in fields.items() for name in (value if isinstance(value, list) else [value])}
    west, south, east, north = AUCKLAND_BOUNDS
    groups, unmatched, rules_at, total = {}, [], {}, 0
    for row in csv_rows(spec["path"], spec["encoding"], columns):
        total += 1
        rules = make_rules(row, today)
        address = " ".join(" ".join(row[column].split()) for column in fields["address"] if row[column].strip())
        if fields.get("suburb") and row[fields["suburb"]].strip():
            address += ", " + row[fields["suburb"]].strip()
        parts = address_parts(address)
        if parts is None:
            unmatched.append((total, address, "no house number and street in the address"))
            continue
        if own:
            try:
                first, second = float(row[fields[own[0]]]), float(row[fields[own[1]]])
            except ValueError:
                unmatched.append((total, address, "no coordinates in the row"))
                continue
            lon, lat = (first, second) if own[0] == "lon" else lonlat_from_nztm(first, second)
            if not (west <= lon <= east and south <= lat <= north):
                unmatched.append((total, address, "its coordinates are outside the Auckland region"))
                continue
            if len(parts[2]) > 1:
                unmatched.append((total, address, "can't tell the street from the suburb; put commas between them, or name the suburb's field in fields.suburb"))
                continue
            place = (round(lon * E5), round(lat * E5), parts[2][0][0])
        else:
            place = locate(parts, index)
            if isinstance(place, str):
                unmatched.append((total, address, place))
                continue
        x, y, road = place
        key = json.dumps(rules, sort_keys=True)
        group = groups.setdefault((road_key(road), key), (rules, Counter(), set()))
        group[1][road] += 1
        group[2].add((x, y))
        rules_at.setdefault((road_key(road), x, y), set()).add(key)

    report_dir.mkdir(parents=True, exist_ok=True)
    unmatched_path = report_dir / UNMATCHED_NAME
    with open(unmatched_path, "w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle)
        writer.writerow(["row", "address", "reason"])
        writer.writerows(unmatched)
    matched = total - len(unmatched)
    if not total:
        raise DataChanged(f"Auckland: {spec['path'].name} has no rows")
    print(f"    {matched} of {total} rows placed on the map ({matched / total:.1%})"
          + (f"; {len(unmatched)} not placed, listed in {unmatched_path}" if unmatched else ""))
    if matched / total < spec["minimumMatched"]:
        raise DataChanged(f"Auckland: only {matched} of {total} rows could be placed on the map, under the "
                          f"{spec['minimumMatched']:.0%} floor. See {unmatched_path}")
    roads, decoded, counts = road_records("collection", groups, spec["maxGapMetres"], spec["simplifyMetres"])
    names = Counter(key for key, _ in groups)
    changing = sorted(name.title() for name, count in names.items() if count > 1)
    unscheduled = sum(not road["rules"] for road in roads)
    shared = sum(len(keys) > 1 for keys in rules_at.values())
    print(f"    {len(names)} roads, {len(changing)} with more than one set of days"
          + (f", such as {', '.join(changing[:5])}" if changing else ""))
    print(f"    collection: {len(roads) - unscheduled} road records with rules, {unscheduled} kept without dates (left to the person); "
          f"{counts['stretches']} stretches, {counts['properties on their own']} of them one property on its own")
    if shared:
        print(f"    note: {shared} address points have rows with different days (units of one building, perhaps); the app calls those uncertain")
    result = {"rows": total, "matched": matched, "matchRate": round(matched / total, 4), "unmatchedFile": str(unmatched_path),
              "addressPoints": dict(index_counts), "roads": len(names), "roadsWithMoreThanOneSetOfDays": len(changing),
              "records": len(roads), "withoutDates": unscheduled, "stretches": counts["stretches"],
              "propertiesOnTheirOwn": counts["properties on their own"], "pointsIn": counts["points"], "pointsOut": counts["vertices"],
              "pointsWithDifferentDays": shared}
    return {"name": "collection", "roads": roads}, decoded, result


def check_points(points, kind, decoded):
    """Properties checked by hand against council's own page must come out the same, as for the
    councils above. A road layer is asked the way the app asks: by the address's street."""
    for point in points:
        if kind == "roads":
            match = match_road(decoded, point["lon"], point["lat"], street_in(point["address"]))
            rules = match[0] if match else []
        else:
            x, y = round(point["lon"] * E5), round(point["lat"] * E5)
            rules = [r for area, absolute in decoded if contains(absolute, x, y) for r in area["rules"]]
        found = {r["bin"]: [r["frequency"], advance(datetime.date.fromisoformat(r["anchor"]), 7 if r["frequency"] == "weekly" else 14,
                                                    point["from"]).isoformat()] for r in rules}
        for bin_type, expected in point["expect"].items():
            if found.get(bin_type) != expected:
                raise DataChanged(f"checked property at {point['lon']}, {point['lat']}: {bin_type} is {found.get(bin_type)}, council said {expected}")
        print(f"    checked property matches council's information: {', '.join(f'{b} {v[1]}' for b, v in point['expect'].items())}")


def update_manifest(out_dir, entry):
    """Puts one council's source in the Acknowledgements manifest, as main() writes it, leaving the
    other councils' entries as they are."""
    manifest = out_dir / "collection-area-sources.json"
    sources = json.loads(manifest.read_text(encoding="utf-8")) if manifest.exists() else []
    source = {key: value for key, value in entry.items() if key != "councilId"}
    kept = []
    for existing in sources:
        ids = [council_id for council_id in existing["councilIds"] if council_id != entry["councilId"]]
        if ids:
            kept.append({**existing, "councilIds": ids})
    same = next((s for s in kept if {k: v for k, v in s.items() if k != "councilIds"} == source), None)
    if same:
        same["councilIds"].append(entry["councilId"])
    else:
        kept.append({"councilIds": [entry["councilId"]], **source})
    kept.sort(key=lambda s: s["publisher"])
    manifest.write_text(json.dumps(kept, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return manifest


def kept_imports(out_dir, today):
    """Manifest entries for the area files a full build doesn't write (Auckland's, imported from a
    local file), so rebuilding the other councils keeps their credit. Nothing unless such a file
    exists. Like a council's calendar, an imported file whose dates have run out stops the build."""
    entries = []
    for council_id in LOCAL_IMPORTS:
        path = out_dir / f"collection-areas-{council_id}.json"
        if not path.exists():
            continue
        document = json.loads(path.read_text(encoding="utf-8"))
        until = document.get("validUntil")
        if until and today > datetime.date.fromisoformat(until):
            raise DataChanged(f"{council_id}: the imported file's dates ran out on {until}. Import council's current file "
                              f"with --auckland, or remove {path.name}")
        print(f"{council_id}: kept as imported on {document['source']['retrieved']}" + (f"; the app offers no dates after {until}" if until else ""))
        entries.append({"councilId": document["councilId"], **document["source"]})
    return entries


def import_auckland(config_path, today, out_dir=OUT, report_dir=None):
    """Builds Auckland's area file from the local files a config describes, adds it to the
    Acknowledgements manifest, and writes a report beside the config. Returns the report."""
    config = auckland_config(config_path)
    out_dir = Path(out_dir)
    report_dir = Path(report_dir) if report_dir else config["base"]
    resources = out_dir.resolve()
    for folder in (config["base"], report_dir.resolve()):
        if folder == resources or resources in folder.parents:
            raise ConfigError(f"keep the config, council's files and the report outside {out_dir}: everything in it ships in the app")
    retrieved, until = config["retrieved"], config["validUntil"]
    if retrieved > today:
        raise ConfigError(f"the config's retrieved ({retrieved}) is after the build date ({today})")
    if (today - retrieved).days >= MAXIMUM_DATA_AGE_DAYS:
        raise DataChanged(f"Auckland: council supplied this file on {retrieved}, {MAXIMUM_DATA_AGE_DAYS} days ago or more. "
                          "The app offers no dates from data that old; ask council for a current file")
    if today > until:
        raise DataChanged(f"Auckland: the config's validUntil ({until}) has passed. Check with council that the data and "
                          "calendar still hold, then update it")
    spec = config[config["kind"]]
    print(f"{AUCKLAND_ID} ({AUCKLAND_PUBLISHER}), from {spec['path'].name}")
    if (until - today).days <= CALENDAR_WARNING_DAYS:
        print(f"    note: validUntil is {until}; the app offers no dates after that")
    seen = Counter()
    make_rules = auckland_rules(config, seen)
    if config["kind"] == "areas":
        layer, decoded, counts = auckland_areas(config, make_rules, today)
    else:
        layer, decoded, counts = auckland_roads(config, make_rules, today, report_dir)
    kind = "roads" if "roads" in layer else "areas"
    if not any(record["rules"] for record in layer[kind]):
        raise DataChanged("Auckland: nothing in the file got collection dates; check the config's fields and values")
    for label, count in sorted(seen.items(), key=lambda item: (-item[1], item[0])):
        print(f"    {count} x {label}")
    check_points(config["points"], kind, decoded)

    document = {
        "format": FORMAT,
        "councilId": AUCKLAND_ID,
        "source": {
            "publisher": AUCKLAND_PUBLISHER,
            "datasets": config["datasets"],
            "url": config["url"],
            "licence": config["licence"][0],
            "licenceURL": config["licence"][1],
            "retrieved": retrieved.isoformat(),
        },
        "validUntil": until.isoformat(),
        "layers": [layer],
    }
    out_dir.mkdir(parents=True, exist_ok=True)
    path = out_dir / f"collection-areas-{AUCKLAND_ID}.json"
    text = json.dumps(document, separators=(",", ":"), ensure_ascii=False)
    path.write_text(text + "\n", encoding="utf-8")
    manifest = update_manifest(out_dir, {"councilId": AUCKLAND_ID, **document["source"]})
    print(f"    {counts['pointsIn']} points simplified to {counts['pointsOut']}; {len(text.encode('utf-8')) / 1024:.0f} KB -> {path}")
    print(f"Sources -> {manifest}")
    report = {"councilId": AUCKLAND_ID, "kind": config["kind"], "input": str(spec["path"]), "buildDate": today.isoformat(),
              "retrieved": retrieved.isoformat(), "validUntil": until.isoformat(),
              "week1Monday": config["week1"].isoformat() if config["week1"] else None,
              "checkedPoints": len(config["points"]), "combinations": dict(seen), **counts,
              "output": str(path), "bytes": len(text.encode("utf-8")) + 1}
    report_dir.mkdir(parents=True, exist_ok=True)
    (report_dir / REPORT_NAME).write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Report -> {report_dir / REPORT_NAME}")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--cache", type=Path)
    parser.add_argument("--today", type=datetime.date.fromisoformat, default=datetime.datetime.now(NZ).date())
    parser.add_argument("--auckland", type=Path, metavar="CONFIG",
                        help="build only Auckland's file, from the local files this JSON config describes")
    parser.add_argument("--out", type=Path, metavar="DIR", help="with --auckland: write here instead of the app's resources")
    args = parser.parse_args()
    if args.auckland:
        try:
            import_auckland(args.auckland, args.today, args.out or OUT)
        except (DataChanged, ConfigError) as error:
            print(f"STOP: {error}", file=sys.stderr)
            sys.exit(1)
        return
    if args.out:
        parser.error("--out only applies with --auckland")
    if args.cache:
        args.cache.mkdir(parents=True, exist_ok=True)
    try:
        kept = kept_imports(OUT, args.today)
        built = [build(council, args.cache, args.today) for council in COUNCILS] + kept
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

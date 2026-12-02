"""Tests for the Auckland import in scripts/build-collection-areas.py, all on made-up data.

Run from the repository root: python3 -m unittest discover -s scripts/tests -v

Nothing here uses the network: the script's downloader is replaced by one that fails the test.
"""
import contextlib
import csv
import datetime
import importlib.util
import io
import json
import math
import re
import struct
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "build-collection-areas.py"
SERVICE = ROOT / "BinDayNZ" / "Services" / "AddressScheduleService.swift"
RESOURCES = ROOT / "BinDayNZ" / "Resources" / "CollectionAreas"

network = mock.patch("urllib.request.urlopen", side_effect=AssertionError("the Auckland import must not use the network"))
urlopen = network.start()


def load_script():
    """The script as a module. Its name has hyphens, so it can't be imported by name."""
    spec = importlib.util.spec_from_file_location("build_collection_areas", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


build = load_script()


def tearDownModule():
    network.stop()


TODAY = datetime.date(2027, 1, 20)  # a Wednesday
E5 = 100_000
TUESDAY_WEEK_1 = [{"bin": "rubbish", "frequency": "weekly", "anchor": "2027-01-26"},
                  {"bin": "recycling", "frequency": "fortnightly", "anchor": "2027-02-02"},
                  {"bin": "foodScraps", "frequency": "weekly", "anchor": "2027-01-26"}]
WEDNESDAY_WEEK_2 = [{"bin": "rubbish", "frequency": "weekly", "anchor": "2027-01-20"},
                    {"bin": "recycling", "frequency": "fortnightly", "anchor": "2027-01-27"}]


# ---------------------------------------------------------------------------------------------
# An independent NZTM2000 projection: Redfearn's series, with the meridian arc integrated
# numerically. The constants are written out again here on purpose, not taken from the script.

A, F = 6378137.0, 1 / 298.257222101
E2 = F * (2 - F)
MERIDIAN, SCALE, FALSE_EASTING, FALSE_NORTHING = 173.0, 0.9996, 1600000.0, 10000000.0


def meridian_arc(phi, steps=2000):
    """Metres along the meridian from the equator to latitude phi (radians), by Simpson's rule."""
    def radius(p):
        return A * (1 - E2) / (1 - E2 * math.sin(p) ** 2) ** 1.5
    h = phi / steps
    return h / 3 * (radius(0) + radius(phi) + sum((4 if i % 2 else 2) * radius(i * h) for i in range(1, steps)))


def redfearn(lon, lat):
    phi, w = math.radians(lat), math.radians(lon - MERIDIAN)
    s, c, t = math.sin(phi), math.cos(phi), math.tan(phi)
    nu = A / math.sqrt(1 - E2 * s * s)
    psi = nu / (A * (1 - E2) / (1 - E2 * s * s) ** 1.5)
    t2, t4, t6 = t ** 2, t ** 4, t ** 6
    east = SCALE * nu * w * c * (
        1 + w ** 2 / 6 * c ** 2 * (psi - t2)
        + w ** 4 / 120 * c ** 4 * (4 * psi ** 3 * (1 - 6 * t2) + psi ** 2 * (1 + 8 * t2) - psi * 2 * t2 + t4)
        + w ** 6 / 5040 * c ** 6 * (61 - 479 * t2 + 179 * t4 - t6))
    north = SCALE * (
        meridian_arc(phi) + nu * s * w ** 2 / 2 * c
        + nu * s * w ** 4 / 24 * c ** 3 * (4 * psi ** 2 + psi - t2)
        + nu * s * w ** 6 / 720 * c ** 5 * (8 * psi ** 4 * (11 - 24 * t2) - 28 * psi ** 3 * (1 - 6 * t2)
                                             + psi ** 2 * (1 - 32 * t2) - psi * 2 * t2 + t4)
        + nu * s * w ** 8 / 40320 * c ** 7 * (1385 - 3111 * t2 + 543 * t4 - t6))
    return FALSE_EASTING + east, FALSE_NORTHING + north


def region_grid():
    west, south, east, north = build.AUCKLAND_BOUNDS
    return [(west + (east - west) * i / 8, south + (north - south) * j / 8) for i in range(9) for j in range(9)]


def metres_between(a, b):
    """Metres between two (lon, lat) points close together."""
    return math.hypot((a[0] - b[0]) * 111_320 * math.cos(math.radians(a[1])), (a[1] - b[1]) * 110_540)


# ---------------------------------------------------------------------------------------------
# Made-up data

NZTM_PRJ = ('PROJCS["NZGD_2000_New_Zealand_Transverse_Mercator",GEOGCS["GCS_NZGD_2000",DATUM["D_NZGD_2000",'
            'SPHEROID["GRS_1980",6378137.0,298.257222101]],PRIMEM["Greenwich",0.0],UNIT["Degree",0.0174532925199433]],'
            'PROJECTION["Transverse_Mercator"],PARAMETER["False_Easting",1600000.0],PARAMETER["False_Northing",10000000.0],'
            'PARAMETER["Central_Meridian",173.0],PARAMETER["Scale_Factor",0.9996],PARAMETER["Latitude_Of_Origin",0.0],UNIT["Meter",1.0]]')
WGS84_PRJ = 'GEOGCS["GCS_WGS_1984",DATUM["D_WGS_1984",SPHEROID["WGS_1984",6378137.0,298.257223563]],PRIMEM["Greenwich",0.0],UNIT["Degree",0.0174532925199433]]'
MOUNT_EDEN_PRJ = ('PROJCS["NZGD_2000_Mount_Eden_Circuit",GEOGCS["GCS_NZGD_2000",DATUM["D_NZGD_2000",SPHEROID["GRS_1980",6378137.0,298.257222101]],'
                  'PRIMEM["Greenwich",0.0],UNIT["Degree",0.0174532925199433]],PROJECTION["Transverse_Mercator"],PARAMETER["False_Easting",400000.0],'
                  'PARAMETER["False_Northing",800000.0],PARAMETER["Central_Meridian",174.7641666666667],PARAMETER["Scale_Factor",0.9999],'
                  'PARAMETER["Latitude_Of_Origin",-36.87972222222222],UNIT["Meter",1.0]]')


def box(west, south, east, north, clockwise=False):
    """A closed rectangle in degrees, anticlockwise as GeoJSON outlines run unless asked otherwise."""
    ring = [[west, south], [east, south], [east, north], [west, north], [west, south]]
    return ring[::-1] if clockwise else ring


# Three areas side by side at Mount Eden, each about 450 m wide: Tuesday in week 1 with food scraps,
# Wednesday in week 2 without (with a hole in it), and one with no collection day.
AREAS = [
    ({"OBJECTID": 1, "Day": "Tuesday", "Week": 1, "Food": "Y"}, [[box(174.755, -36.885, 174.760, -36.880)]]),
    ({"OBJECTID": 2, "Day": "Wednesday", "Week": 2, "Food": "N"},
     [[box(174.760, -36.885, 174.765, -36.880), box(174.762, -36.883, 174.763, -36.882, clockwise=True)]]),
    ({"OBJECTID": 3, "Day": "None", "Week": 1, "Food": "N"}, [[box(174.765, -36.885, 174.770, -36.880)]]),
]
IN_TUESDAY, IN_WEDNESDAY, IN_HOLE, IN_NO_DAY = (174.7575, -36.8825), (174.7610, -36.8845), (174.7625, -36.8825), (174.7675, -36.8825)


def projected(polygons):
    return [[[list(redfearn(x, y)) for x, y in ring] for ring in polygon] for polygon in polygons]


def geojson(path, nztm=False, crs=True):
    features = [{"type": "Feature", "properties": props,
                 "geometry": {"type": "MultiPolygon", "coordinates": projected(polygons) if nztm else polygons}}
                for props, polygons in AREAS]
    data = {"type": "FeatureCollection", "features": features}
    if nztm and crs:
        data["crs"] = {"type": "name", "properties": {"name": "urn:ogc:def:crs:EPSG::2193"}}
    path.write_text(json.dumps(data), encoding="utf-8")


def shapefile(path, nztm=False, prj=None, areas=AREAS, extra=()):
    """A zipped polygon shapefile written straight from the format's description: big-endian file
    code and lengths, little-endian everything else, outlines clockwise and holes anticlockwise."""
    records = []
    for props, polygons in areas:
        rings = []
        for polygon in (projected(polygons) if nztm else polygons):
            for index, ring in enumerate(polygon):
                clockwise = sum(ring[i - 1][0] * p[1] - p[0] * ring[i - 1][1] for i, p in enumerate(ring)) < 0
                rings.append(ring if clockwise == (index == 0) else ring[::-1])
        records.append((props, rings))
    body = b""
    for number, (_, rings) in enumerate(records, 1):
        points = [p for ring in rings for p in ring]
        starts = [sum(len(ring) for ring in rings[:i]) for i in range(len(rings))]
        xs, ys = [p[0] for p in points], [p[1] for p in points]
        content = struct.pack("<i4d2i", 5, min(xs), min(ys), max(xs), max(ys), len(rings), len(points))
        content += struct.pack(f"<{len(starts)}i", *starts) + b"".join(struct.pack("<2d", p[0], p[1]) for p in points)
        body += struct.pack(">2i", number, len(content) // 2) + content
    shp = struct.pack(">6i", 9994, 0, 0, 0, 0, 0) + struct.pack(">i", (100 + len(body)) // 2) + struct.pack("<2i", 1000, 5) + bytes(64) + body

    columns = [("OBJECTID", "N", 9), ("Day", "C", 12), ("Week", "N", 4), ("Food", "C", 1)]
    dbf = struct.pack("<4BIHH20x", 3, 127, 1, 20, len(records), 32 + 32 * len(columns) + 1, 1 + sum(c[2] for c in columns))
    for name, kind, length in columns:
        dbf += struct.pack("<11sc4xBB14x", name.encode("ascii"), kind.encode("ascii"), length, 0)
    dbf += b"\r"
    for props, _ in records:
        dbf += b" " + b"".join((str(props[name]).rjust(length) if kind == "N" else str(props[name]).ljust(length)).encode("utf-8")
                               for name, kind, length in columns)
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("collection/Collection_Days.shp", shp)
        archive.writestr("collection/Collection_Days.dbf", dbf + b"\x1a")
        archive.writestr("collection/Collection_Days.shx", b"")
        if prj:
            archive.writestr("collection/Collection_Days.prj", prj)
        for name, content in extra:
            archive.writestr(name, content)


def config(shape, **changes):
    """A complete config for one shape of data; `changes` replaces top-level keys, and a value of None removes one."""
    data = {
        "kind": shape,
        "datasets": ["Made-up collection days"],
        "url": "https://example.org/auckland-collection-days",
        "licence": {"name": "CC BY 4.0", "url": "https://creativecommons.org/licenses/by/4.0/"},
        "retrieved": "2027-01-15",
        "validUntil": "2027-06-30",
        "week1Monday": "2027-01-04",
        "fields": {"day": "Day", "week": "Week", "foodScraps": "Food"},
        "values": {"day": {"Monday": "monday", "Tuesday": "tuesday", "Wednesday": "wednesday", "Thursday": "thursday",
                           "Friday": "friday", "None": None},
                   "week": {"1": 1, "2": 2}, "foodScraps": {"Y": True, "N": False}},
    }
    if shape == "areas":
        data["areas"] = {"path": "areas.geojson"}
    else:
        data["fields"]["address"] = "Address"
        data["properties"] = {"path": "properties.csv", "addresses": {"path": "nz-addresses.csv"}}
    data.update(changes)
    return {key: value for key, value in data.items() if value is not None}


def decode(flat):
    points, x, y = [], 0, 0
    for i in range(0, len(flat), 2):
        x, y = x + flat[i], y + flat[i + 1]
        points.append((x, y))
    return points


def area_at(document, lon, lat):
    """The areas of the written file that hold a point, the way the app tests it (even-odd over every ring)."""
    x, y = lon * E5, lat * E5
    return [area for area in document["layers"][0]["areas"] if build.contains([decode(ring) for ring in area["rings"]], x, y)]


def roads_of(document):
    return [(record, [decode(line) for line in record["lines"]]) for record in document["layers"][0]["roads"]]


class Workspace(unittest.TestCase):
    """A folder for council's files and the config, and another standing in for the app's resources."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.council, self.out = Path(folder.name) / "council", Path(folder.name) / "out"
        self.council.mkdir()
        self.out.mkdir()

    def run_import(self, settings, today=TODAY):
        """Runs the import; returns its report, the written area file and what it printed."""
        (self.council / "config.json").write_text(json.dumps(settings), encoding="utf-8")
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            report = build.import_auckland(self.council / "config.json", today, out_dir=self.out)
        document = json.loads((self.out / "collection-areas-auckland-council.json").read_text(encoding="utf-8"))
        return report, document, printed.getvalue()

    def refuses(self, settings, error, words, today=TODAY):
        """The import must stop with this error, and leave the app's resources as they were."""
        (self.council / "config.json").write_text(json.dumps(settings), encoding="utf-8")
        before = {path.name: path.read_bytes() for path in self.out.iterdir()}
        with self.assertRaises(error) as raised, contextlib.redirect_stdout(io.StringIO()):
            build.import_auckland(self.council / "config.json", today, out_dir=self.out)
        self.assertIn(words, str(raised.exception))
        self.assertEqual(type(raised.exception), error)
        self.assertEqual({path.name: path.read_bytes() for path in self.out.iterdir()}, before, "a refused build must write nothing")


# ---------------------------------------------------------------------------------------------


class ScriptLoading(unittest.TestCase):
    def test_importing_the_script_runs_nothing(self):
        self.assertEqual(build.__name__, "build_collection_areas")
        self.assertEqual(build._downloads, {}, "importing must not download anything")
        urlopen.assert_not_called()

    def test_auckland_is_not_one_of_the_downloaded_councils(self):
        self.assertNotIn(build.AUCKLAND_ID, [council["councilId"] for council in build.COUNCILS])
        self.assertEqual(build.AUCKLAND_ID, "auckland-council")
        directory = (ROOT / "BinDayNZ" / "Models" / "Council.swift").read_text(encoding="utf-8")
        self.assertIn(f'id: "{build.AUCKLAND_ID}", name: "{build.AUCKLAND_PUBLISHER}"', directory)

    def test_the_apps_limits_are_the_scripts(self):
        service = SERVICE.read_text(encoding="utf-8")
        for name, value in (("boundaryMargin", build.BOUNDARY_MARGIN_M), ("roadReach", build.ROAD_REACH_M),
                            ("maximumDataAgeInDays", build.MAXIMUM_DATA_AGE_DAYS)):
            found = re.search(r"static let %s(?:: \w+)? = (\d+)" % name, service)
            self.assertIsNotNone(found, name)
            self.assertEqual(float(found.group(1)), float(value), name)


class Projection(unittest.TestCase):
    def test_forward_and_inverse_round_trip_across_the_region(self):
        for lon, lat in region_grid():
            back = build.lonlat_from_nztm(*build.nztm_from_lonlat(lon, lat))
            self.assertAlmostEqual(back[0], lon, delta=1e-10)
            self.assertAlmostEqual(back[1], lat, delta=1e-10)

    def test_agrees_with_redfearns_series_to_a_centimetre(self):
        worst = 0.0
        for lon, lat in region_grid():
            easting, northing = redfearn(lon, lat)
            ours = build.nztm_from_lonlat(lon, lat)
            worst = max(worst, abs(ours[0] - easting), abs(ours[1] - northing),
                        metres_between(build.lonlat_from_nztm(easting, northing), (lon, lat)))
        self.assertLess(worst, 0.01)

    def test_the_central_meridian_keeps_its_easting_and_scales_the_meridian_arc(self):
        for lat in (-37.5, -36.85, -35.8):
            easting, northing = build.nztm_from_lonlat(173.0, lat)
            self.assertAlmostEqual(easting, 1_600_000, delta=1e-6)
            self.assertAlmostEqual(northing, 10_000_000 + 0.9996 * meridian_arc(math.radians(lat)), delta=0.001)

    def test_central_auckland_lands_where_nztm_maps_put_it(self):
        # The Sky Tower, to guard the projection's constants: NZTM maps show central Auckland near 1,757,000 E, 5,920,500 N.
        easting, northing = build.nztm_from_lonlat(174.7622, -36.8485)
        self.assertLess(math.hypot(easting - 1_757_000, northing - 5_920_500), 1500)
        lon, lat = build.lonlat_from_nztm(1_757_000, 5_920_500)
        self.assertLess(metres_between((lon, lat), (174.7622, -36.8485)), 1500)

    def test_the_coordinate_system_is_read_from_names_and_prj_files(self):
        self.assertEqual(build.crs_kind("urn:ogc:def:crs:EPSG::2193", "x"), "nztm")
        self.assertEqual(build.crs_kind("NZGD2000 / New Zealand Transverse Mercator 2000", "x"), "nztm")
        self.assertEqual(build.crs_kind("urn:ogc:def:crs:OGC:1.3:CRS84", "x"), "lonlat")
        self.assertEqual(build.crs_kind("EPSG:4326", "x"), "lonlat")
        self.assertIsNone(build.crs_kind(None, "x"))
        self.assertEqual(build.crs_of_prj(NZTM_PRJ, "x"), "nztm")
        self.assertEqual(build.crs_of_prj(WGS84_PRJ, "x"), "lonlat")
        for unreadable in (lambda: build.crs_kind("EPSG:27200", "x"), lambda: build.crs_of_prj(MOUNT_EDEN_PRJ, "x")):
            with self.assertRaises(build.DataChanged):
                unreadable()


class AreaFiles(Workspace):
    def check_areas(self, document):
        areas = document["layers"][0]["areas"]
        self.assertEqual([bool(area["rules"]) for area in areas], [True, True, False])
        self.assertEqual(areas[0]["rules"], TUESDAY_WEEK_1)
        self.assertEqual(areas[1]["rules"], WEDNESDAY_WEEK_2)
        self.assertEqual([area["id"] for area in area_at(document, *IN_TUESDAY)], ["collection-1"])
        self.assertEqual([area["id"] for area in area_at(document, *IN_WEDNESDAY)], ["collection-2"])
        self.assertEqual(area_at(document, *IN_HOLE), [], "a hole in an area is outside it")
        self.assertEqual([area["rules"] for area in area_at(document, *IN_NO_DAY)], [[]])
        # Corners are where the made-up data put them, to the metre the file stores.
        west, south, east, north = areas[0]["bbox"]
        self.assertLessEqual(max(abs(west - 17475500), abs(south + 3688500), abs(east - 17476000), abs(north + 3688000)), 1)

    def test_geojson_in_longitude_and_latitude(self):
        geojson(self.council / "areas.geojson")
        report, document, printed = self.run_import(config("areas"))
        self.check_areas(document)
        self.assertEqual((report["areas"], report["withoutDates"], report["dropped"]), (3, 1, 0))
        self.assertIn("2 areas with rules, 1 kept without dates", printed)
        self.assertEqual(report["combinations"], {"Tuesday, rubbish, recycling week 1, food scraps": 1,
                                                  "Wednesday, rubbish, recycling week 2": 1, "no collection day": 1})

    def test_geojson_in_nztm(self):
        geojson(self.council / "areas.geojson", nztm=True)
        self.check_areas(self.run_import(config("areas"))[1])

    def test_nztm_without_a_named_coordinate_system_is_recognised_by_its_size(self):
        geojson(self.council / "areas.geojson", nztm=True, crs=False)
        self.check_areas(self.run_import(config("areas"))[1])

    def test_zipped_shapefile_in_nztm(self):
        shapefile(self.council / "areas.zip", nztm=True, prj=NZTM_PRJ, extra=[("__MACOSX/collection/._Collection_Days.shp", b"junk")])
        self.check_areas(self.run_import(config("areas", areas={"path": "areas.zip"}))[1])

    def test_zipped_shapefile_in_longitude_and_latitude(self):
        shapefile(self.council / "areas.zip", prj=WGS84_PRJ)
        self.check_areas(self.run_import(config("areas", areas={"path": "areas.zip"}))[1])

    def test_shapefile_without_a_prj_and_the_config_naming_the_coordinate_system(self):
        shapefile(self.council / "areas.zip", nztm=True)
        self.check_areas(self.run_import(config("areas", areas={"path": "areas.zip"}))[1])
        self.check_areas(self.run_import(config("areas", areas={"path": "areas.zip", "crs": "EPSG:2193"}))[1])

    def test_a_shapefile_in_another_projection_stops_the_build(self):
        shapefile(self.council / "areas.zip", nztm=True, prj=MOUNT_EDEN_PRJ)
        self.refuses(config("areas", areas={"path": "areas.zip"}), build.DataChanged, "neither NZTM2000 nor longitude and latitude")

    def test_shapes_outside_the_region_stop_the_build(self):
        # NZTM coordinates declared as degrees can't be in Auckland, and neither can a swapped pair.
        shapefile(self.council / "areas.zip", nztm=True, prj=WGS84_PRJ)
        self.refuses(config("areas", areas={"path": "areas.zip"}), build.DataChanged, "outside the Auckland region")
        swapped = {"type": "FeatureCollection", "features": [
            {"type": "Feature", "properties": AREAS[0][0],
             "geometry": {"type": "Polygon", "coordinates": [[[y, x] for x, y in box(174.755, -36.885, 174.760, -36.880)]]}}]}
        (self.council / "areas.geojson").write_text(json.dumps(swapped), encoding="utf-8")
        self.refuses(config("areas"), build.DataChanged, "neither NZTM2000 nor longitude and latitude")
        # Somewhere else in New Zealand, in either coordinate system.
        swapped["features"][0]["geometry"]["coordinates"] = [box(174.77, -41.29, 174.78, -41.28)]
        (self.council / "areas.geojson").write_text(json.dumps(swapped), encoding="utf-8")
        self.refuses(config("areas"), build.DataChanged, "outside the Auckland region")
        swapped["features"][0]["geometry"]["coordinates"] = projected([[box(174.77, -41.29, 174.78, -41.28)]])[0]
        (self.council / "areas.geojson").write_text(json.dumps(swapped), encoding="utf-8")
        self.refuses(config("areas"), build.DataChanged, "outside the Auckland region")

    def test_a_shapefile_of_lines_or_missing_its_fields_stops_the_build(self):
        with zipfile.ZipFile(self.council / "areas.zip", "w") as archive:
            archive.writestr("roads.shp", struct.pack(">6i", 9994, 0, 0, 0, 0, 0) + struct.pack(">i", 50) + struct.pack("<2i", 1000, 3) + bytes(64))
            archive.writestr("roads.dbf", b"")
        self.refuses(config("areas", areas={"path": "areas.zip"}), build.DataChanged, "not polygons")
        with zipfile.ZipFile(self.council / "areas.zip", "w") as archive:
            archive.writestr("areas.shp", b"")
        self.refuses(config("areas", areas={"path": "areas.zip"}), build.DataChanged, "no .dbf")

    def test_one_shape_per_property_can_be_merged_into_blocks(self):
        # Two adjoining properties with the same days become one area with no line between them.
        properties = [({"OBJECTID": 1, "Day": "Tuesday", "Week": 1, "Food": "Y"}, [[box(174.7550, -36.8810, 174.7555, -36.8805)]]),
                      ({"OBJECTID": 2, "Day": "Tuesday", "Week": 1, "Food": "Y"}, [[box(174.7555, -36.8810, 174.7560, -36.8805)]]),
                      ({"OBJECTID": 3, "Day": "Wednesday", "Week": 2, "Food": "N"}, [[box(174.7560, -36.8810, 174.7565, -36.8805)]])]
        shapefile(self.council / "areas.zip", nztm=True, prj=NZTM_PRJ, areas=properties)
        report, document, _ = self.run_import(config("areas", areas={"path": "areas.zip", "dissolve": True}))
        areas = document["layers"][0]["areas"]
        self.assertEqual(sorted(json.dumps(area["rules"]) for area in areas), sorted(map(json.dumps, (TUESDAY_WEEK_1, WEDNESDAY_WEEK_2))))
        tuesday = next(area for area in areas if area["rules"] == TUESDAY_WEEK_1)
        self.assertEqual(len(tuesday["rings"]), 1)
        self.assertEqual(len(decode(tuesday["rings"][0])), 5, "one rectangle around both properties")
        self.assertEqual(report["areas"], 2)


class ShapefileParts(unittest.TestCase):
    """The readers' corners that the made-up area files above don't reach."""

    def dbf(self, columns, rows, flags=None):
        data = struct.pack("<4BIHH20x", 3, 127, 1, 20, len(rows), 32 + 32 * len(columns) + 1, 1 + sum(c[2] for c in columns))
        for name, kind, length in columns:
            data += struct.pack("<11sc4xBB14x", name.encode("ascii"), kind.encode("ascii"), length, 0)
        data += b"\r"
        for index, row in enumerate(rows):
            data += (flags or {}).get(index, b" ") + b"".join(cell.ljust(length) for cell, (_, _, length) in zip(row, columns))
        return data + b"\x1a"

    def test_dbf_values_by_type(self):
        columns = [("Name", "C", 12), ("Week", "N", 4), ("Area", "F", 10), ("Food", "L", 1), ("Since", "D", 8)]
        rows = [("M\u0101ngere".encode("utf-8"), b"   1", b"      12.5", b"T", b"20260701"),
                (b"deleted", b"   2", b"", b"F", b""),
                (b"", b"", b"**********", b"?", b""),
                (b"Caf\xe9", b" 1.0", b"1e3", b"n", b"")]
        records = build.dbf_records(self.dbf(columns, rows, flags={1: b"*"}), "utf-8", "made-up.dbf")
        self.assertEqual(records, [
            {"Name": "M\u0101ngere", "Week": 1, "Area": 12.5, "Food": True, "Since": "20260701"},
            None,
            {"Name": "", "Week": None, "Area": None, "Food": None, "Since": ""},
            {"Name": "Caf\u00e9", "Week": 1.0, "Area": 1000.0, "Food": False, "Since": ""},
        ])
        self.assertEqual(build.dbf_records(self.dbf(columns, rows[3:]), "cp1252", "made-up.dbf")[0]["Name"], "Caf\u00e9")
        with self.assertRaises(build.DataChanged):
            build.dbf_records(self.dbf(columns, rows)[:-40], "utf-8", "made-up.dbf")

    def test_the_text_encoding_comes_from_the_cpg(self):
        self.assertEqual(build.dbf_encoding(b"UTF-8\n"), "utf-8")
        self.assertEqual(build.dbf_encoding(b"1252"), "cp1252")
        self.assertEqual(build.dbf_encoding(b"ISO-8859-1"), "iso8859-1")
        self.assertEqual(build.dbf_encoding(None), "utf-8")
        self.assertEqual(build.dbf_encoding(b"nonsense"), "utf-8")

    def shp(self, kind, contents):
        body = b"".join(struct.pack(">2i", number, len(content) // 2) + content for number, content in enumerate(contents, 1))
        return struct.pack(">6i", 9994, 0, 0, 0, 0, 0) + struct.pack(">i", (100 + len(body)) // 2) + struct.pack("<2i", 1000, kind) + bytes(64) + body

    def polygon(self, kind, rings, tail=b""):
        points = [p for ring in rings for p in ring]
        starts = [sum(len(ring) for ring in rings[:i]) for i in range(len(rings))]
        return (struct.pack("<i4d2i", kind, 0, 0, 0, 0, len(rings), len(points)) + struct.pack(f"<{len(starts)}i", *starts)
                + b"".join(struct.pack("<2d", *p) for p in points) + tail)

    def test_shapes_with_heights_empty_records_and_several_parts(self):
        square = [(0.0, 0.0), (0.0, 1.0), (1.0, 1.0), (1.0, 0.0), (0.0, 0.0)]
        other = [(5.0, 5.0), (5.0, 6.0), (6.0, 6.0), (6.0, 5.0), (5.0, 5.0)]
        heights = struct.pack("<7d", 0, 9, 1, 2, 3, 4, 5) + struct.pack("<7d", 0, 0, 0, 0, 0, 0, 0)  # z and m after the points
        shapes = build.shapefile_shapes(self.shp(15, [struct.pack("<i", 0), self.polygon(15, [square], heights),
                                                      self.polygon(15, [square, other], heights * 2)]), "made-up.shp")
        self.assertEqual(shapes, [[], [square], [square, other]])
        with self.assertRaises(build.DataChanged):
            build.shapefile_shapes(self.shp(5, [self.polygon(5, [square])])[:-8], "made-up.shp")
        with self.assertRaises(build.DataChanged):
            build.shapefile_shapes(b"not a shapefile", "made-up.shp")

    def test_holes_go_to_the_outline_around_them(self):
        outline = [(0, 0), (0, 10), (10, 10), (10, 0), (0, 0)]       # clockwise
        hole = [(2, 2), (4, 2), (4, 4), (2, 4), (2, 2)]              # anticlockwise
        island = [(20, 0), (20, 5), (25, 5), (25, 0), (20, 0)]       # clockwise
        as_lists = lambda ring: [list(p) for p in ring]
        self.assertEqual(build.polygons_from_rings([outline, hole, island]), [[as_lists(outline), as_lists(hole)], [as_lists(island)]])
        # A writer that draws every ring anticlockwise: each is an outline of its own.
        self.assertEqual(build.polygons_from_rings([outline[::-1], island[::-1]]), [[as_lists(outline[::-1])], [as_lists(island[::-1])]])
        self.assertEqual(build.polygons_from_rings([[(0, 0), (1, 1), (0, 0)]]), [], "three points are no ring")

    def test_csv_rows_cope_with_short_and_long_rows(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "rows.csv"
            path.write_text("\ufeff Address ,Day\n1 Valley Road\n2 Valley Road,Tuesday,extra\n", encoding="utf-8")
            self.assertEqual(list(build.csv_rows(path, "utf-8-sig", {"Address", "Day"})),
                             [{"Address": "1 Valley Road", "Day": ""}, {"Address": "2 Valley Road", "Day": "Tuesday"}])
            with self.assertRaises(build.DataChanged):
                list(build.csv_rows(path, "utf-8-sig", {"Week"}))
            with self.assertRaises(build.ConfigError):
                list(build.csv_rows(Path(folder) / "missing.csv", "utf-8-sig", set()))


class Rules(Workspace):
    def rules(self, props, settings=None):
        (self.council / "config.json").write_text(json.dumps(settings or config("areas")), encoding="utf-8")
        return build.auckland_rules(build.auckland_config(self.council / "config.json"), build.Counter())(props, TODAY)

    def test_week_1_and_week_2_recycling_fall_in_alternate_weeks(self):
        # Week 1 Mondays: 4 and 18 January, 1 February 2027. Today is Wednesday 20 January.
        self.assertEqual(self.rules({"Day": "Tuesday", "Week": 1, "Food": "Y"}), TUESDAY_WEEK_1)
        self.assertEqual(self.rules({"Day": "Tuesday", "Week": 2, "Food": "Y"})[1], {"bin": "recycling", "frequency": "fortnightly", "anchor": "2027-01-26"})
        self.assertEqual(self.rules({"Day": "Wednesday", "Week": 2, "Food": "N"}), WEDNESDAY_WEEK_2)
        self.assertEqual(self.rules({"Day": "Wednesday", "Week": 1, "Food": "N"})[1]["anchor"], "2027-01-20", "today, in a Week 1")
        self.assertEqual(self.rules({"Day": "Friday", "Week": 1, "Food": "N"})[1]["anchor"], "2027-01-22")
        self.assertEqual(self.rules({"Day": "Friday", "Week": 2, "Food": "N"})[1]["anchor"], "2027-01-29")
        self.assertEqual(self.rules({"Day": "Monday", "Week": 1, "Food": "N"})[1]["anchor"], "2027-02-01")

    def test_food_scraps_only_where_the_property_has_them(self):
        self.assertIn("foodScraps", [r["bin"] for r in self.rules({"Day": "Tuesday", "Week": 1, "Food": "Y"})])
        self.assertNotIn("foodScraps", [r["bin"] for r in self.rules({"Day": "Tuesday", "Week": 1, "Food": "N"})])
        everywhere = config("areas", fields={"day": "Day", "week": "Week"}, defaults={"foodScraps": True})
        self.assertIn("foodScraps", [r["bin"] for r in self.rules({"Day": "Tuesday", "Week": 1}, everywhere)])

    def test_values_are_read_whatever_their_case_spacing_or_number_type(self):
        self.assertEqual(self.rules({"Day": " TUESDAY ", "Week": 1.0, "Food": "y"}), TUESDAY_WEEK_1)
        self.assertEqual(self.rules({"Day": "tuesday", "Week": "1", "Food": "Y"}), TUESDAY_WEEK_1)

    def test_no_day_means_no_dates_and_no_week_means_no_recycling(self):
        self.assertEqual(self.rules({"Day": "None", "Week": 1, "Food": "Y"}), [])
        settings = config("areas")
        settings["values"]["week"].update({"": None, "Every week": "weekly"})
        self.assertEqual([r["bin"] for r in self.rules({"Day": "Tuesday", "Week": None, "Food": "Y"}, settings)], ["rubbish", "foodScraps"])
        self.assertEqual(self.rules({"Day": "Tuesday", "Week": "Every week", "Food": "N"}, settings)[1],
                         {"bin": "recycling", "frequency": "weekly", "anchor": "2027-01-26"})

    def test_a_value_the_config_does_not_explain_stops_the_build(self):
        for props, words in (({"Day": "Saturday", "Week": 1, "Food": "Y"}, "'Saturday'"),
                             ({"Day": "Tuesday", "Week": 3, "Food": "Y"}, "'3'"),
                             ({"Day": "Tuesday", "Week": 1, "Food": "Maybe"}, "'Maybe'"),
                             ({"Day": "Tuesday", "Week": None, "Food": "Y"}, "''")):
            with self.assertRaises(build.DataChanged) as raised:
                self.rules(props)
            self.assertIn(words, str(raised.exception))
        with self.assertRaises(build.DataChanged) as raised:
            self.rules({"Day": "Tuesday", "Food": "Y"})
        self.assertIn("no field 'Week'", str(raised.exception))

    def test_an_unknown_value_in_the_file_writes_nothing(self):
        geojson(self.council / "areas.geojson")
        settings = config("areas")
        del settings["values"]["day"]["Wednesday"]
        self.refuses(settings, build.DataChanged, "'Wednesday'")


class ConfigRefusals(Workspace):
    def setUp(self):
        super().setUp()
        geojson(self.council / "areas.geojson")

    def test_a_complete_config_builds(self):
        self.assertEqual(self.run_import(config("areas"))[1]["councilId"], "auckland-council")

    def test_nothing_is_built_without_the_week_1_anchor_the_licence_or_the_expiry(self):
        for change, words in (
            ({"week1Monday": None}, "week1Monday"),
            ({"week1Monday": "2027-01-05"}, "is a Tuesday, not a Monday"),
            ({"licence": None}, "licence.name"),
            ({"licence": {"name": "CC BY 4.0"}}, "licence.url"),
            ({"licence": {"name": "CC BY 4.0", "url": "creativecommons.org"}}, "licence.url"),
            ({"validUntil": None}, "validUntil"),
            ({"validUntil": "June 2027"}, "validUntil"),
            ({"retrieved": None}, "retrieved"),
            ({"retrieved": "2027-02-01"}, "after the build date"),
            ({"datasets": []}, "datasets"),
            ({"url": None}, "url"),
            ({"kind": "roads"}, "kind"),
            ({"areas": None}, "areas"),
            ({"valid_until": "2027-06-30"}, "valid_until"),
        ):
            with self.subTest(change=change):
                self.refuses(config("areas", **change), build.ConfigError, words)

    def test_the_fields_and_what_their_values_mean_must_be_stated(self):
        def with_fields(**fields):
            return config("areas", fields={"day": "Day", "week": "Week", "foodScraps": "Food", **fields})
        for settings, words in (
            (config("areas", fields={"week": "Week", "foodScraps": "Food"}), "fields.day"),
            (config("areas", fields={"day": "Day", "foodScraps": "Food"}), "fields.week"),
            (config("areas", fields={"day": "Day", "week": "Week"}), "defaults.foodScraps"),
            (with_fields(colour="Lid"), "colour"),
            (with_fields(address="Address"), "only apply to kind"),
            (config("areas", values={"day": {"Tuesday": "tuesday"}, "week": {"1": 1}}), "values.foodScraps"),
            (config("areas", values={"day": {"Tuesday": "someday"}, "week": {"1": 1}, "foodScraps": {"Y": True}}), "weekday name"),
            (config("areas", values={"day": {"Tuesday": "tuesday"}, "week": {"1": True}, "foodScraps": {"Y": True}}), "values.week"),
            (config("areas", values={"day": {"Tuesday": "tuesday"}, "week": {"1": 1}, "foodScraps": {"Y": "yes"}}), "true or false"),
            (config("areas", values={"day": {"Tuesday": "tuesday", "tuesday ": "tuesday"}, "week": {"1": 1}, "foodScraps": {"Y": True}}), "twice"),
            (config("areas", areas={"path": "areas.geojson", "crs": "EPSG:27200"}), "can't read"),
        ):
            with self.subTest(words=words):
                self.refuses(settings, build.ConfigError, words)

    def test_recycling_can_be_left_to_the_person_when_the_data_has_no_week(self):
        settings = config("areas", fields={"day": "Day", "foodScraps": "Food"}, defaults={"recycling": False}, week1Monday=None)
        areas = self.run_import(settings)[1]["layers"][0]["areas"]
        self.assertEqual([r["bin"] for r in areas[0]["rules"]], ["rubbish", "foodScraps"])

    def test_data_past_its_expiry_or_too_old_for_the_app_stops_the_build(self):
        self.refuses(config("areas"), build.DataChanged, "validUntil (2027-06-30) has passed", today=datetime.date(2027, 7, 1))
        self.refuses(config("areas", validUntil="2029-01-01"), build.DataChanged, "400 days", today=datetime.date(2028, 2, 19))
        self.assertIn("note: validUntil is 2027-06-30", self.run_import(config("areas"), today=datetime.date(2027, 6, 1))[2])

    def test_councils_files_and_the_report_stay_out_of_the_apps_resources(self):
        geojson(self.out / "areas.geojson")
        (self.out / "config.json").write_text(json.dumps(config("areas")), encoding="utf-8")
        with self.assertRaises(build.ConfigError) as raised:
            build.import_auckland(self.out / "config.json", TODAY, out_dir=self.out)
        self.assertIn("ships in the app", str(raised.exception))

    def test_a_missing_file_or_one_of_another_kind_is_refused(self):
        self.refuses(config("areas", areas={"path": "elsewhere.geojson"}), build.ConfigError, "is not there")
        (self.council / "areas.gdb").write_text("")
        self.refuses(config("areas", areas={"path": "areas.gdb"}), build.ConfigError, "zipped shapefile")


class Documentation(Workspace):
    def test_the_example_configs_in_the_docs_are_ones_the_script_accepts(self):
        text = (ROOT / "docs" / "auckland-data-import.md").read_text(encoding="utf-8")
        examples = re.findall(r"```json\n(.*?)```", text, re.S)
        self.assertEqual([json.loads(example)["kind"] for example in examples], ["areas", "properties"])
        for example in examples:
            (self.council / "config.json").write_text(example, encoding="utf-8")
            settings = build.auckland_config(self.council / "config.json")
            self.assertEqual(settings["week1"].weekday(), 0)
            self.assertEqual(len(settings["points"]), 1)
        self.assertEqual(settings["properties"]["addresses"]["fields"],
                         {"address": "full_address", "road": "full_road_name", "lon": "gd2000_xcoord", "lat": "gd2000_ycoord"})
        # Every key the config understands is in the docs' table.
        for key in (*build.CONFIG_KEYS, *build.RULE_FIELDS, *build.PLACE_FIELDS):
            self.assertRegex(text, r"`[\w.]*\b%s\b" % key, key)


class RoadNames(unittest.TestCase):
    def test_road_keys_are_the_apps(self):
        # The examples in AddressScheduleServiceTests.testRoadNamesMatchAcrossSpellings.
        key = build.road_key
        self.assertEqual(key("Gladstone Rd"), "GLADSTONE ROAD")
        self.assertEqual(key("GLADSTONE ROAD"), "GLADSTONE ROAD")
        self.assertEqual(key("Te Hāpara Cres"), "TE HAPARA CRESCENT")
        self.assertEqual(key("Gladstone Rd S"), "GLADSTONE ROAD SOUTH")
        self.assertEqual(key("Gladstone Road South"), "GLADSTONE ROAD SOUTH")
        self.assertEqual(key("O’Brien St"), key("OBRIEN STREET"))
        self.assertEqual(key("St Johns Rd"), "ST JOHNS ROAD")
        self.assertEqual(key("West St"), "WEST STREET")
        self.assertEqual(key("Lytton West"), "LYTTON WEST")
        self.assertEqual(key(key("Te Hāpara Cres")), key("Te Hāpara Cres"), "a key is its own key")

    def test_the_road_types_are_the_apps(self):
        service = SERVICE.read_text(encoding="utf-8")
        block = service[service.index("private static let roadTypes = ["):service.index("private static let directions")]
        self.assertEqual(dict(re.findall(r'"([A-Z]+)": "([A-Z]+)"', block)), build.ROAD_TYPES)
        directions = service[service.index("private static let directions = ["):].split("]", 1)[0]
        self.assertEqual(dict(re.findall(r'"([A-Z]+)": "([A-Z]+)"', directions)), build.DIRECTIONS)

    def test_the_street_is_found_as_the_app_finds_it(self):
        # The examples in AddressScheduleServiceTests.testTheStreetComesFromTheAddressesFirstPart.
        street = build.street_in
        self.assertEqual(street("12A Gore St, Bluff"), "Gore St")
        self.assertEqual(street("2/14 Valley Road, Mount Eden, Auckland 1024"), "Valley Road")
        self.assertEqual(street("Mollys Way, Lytton West, Gisborne"), "Mollys Way")
        self.assertEqual(street("123 State Highway 35, Tolaga Bay"), "State Highway 35")
        self.assertIsNone(street("12, Gisborne"))
        self.assertIsNone(street(""))
        self.assertIsNone(street(None))


# Address points like LINZ's NZ Addresses: Valley Road in Mount Eden with a house every 13 m on each
# side, a unit, a street with a macron, and one house number and road in two suburbs.
VALLEY = [(number, 174.7600 + 0.00015 * ((number - 1) // 2), -36.8800 if number % 2 == 0 else -36.8803) for number in range(1, 41)]


def address_points(path, extra=()):
    rows = [(f"{number} Valley Road, Mount Eden, Auckland", "Valley Road", lon, lat, "Auckland") for number, lon, lat in VALLEY]
    rows += [
        ("2/14 Valley Road, Mount Eden, Auckland", "Valley Road", 174.76091, -36.88001, "Auckland"),
        ("Flat 3, 16 Valley Road, Mount Eden, Auckland", "Valley Road", 174.76106, -36.88001, "Auckland"),
        ("7 Māngere Road, Ōtāhuhu, Auckland", "Māngere Road", 174.8400, -36.9500, "Auckland"),
        ("5 Queen Street, Onehunga, Auckland", "Queen Street", 174.7850, -36.9230, "Auckland"),
        ("5 Queen Street, Northcote, Auckland", "Queen Street", 174.7480, -36.8050, "Auckland"),
        ("9 Park Avenue, Saint Heliers, Auckland", "Park Avenue", 174.8600, -36.8520, "Auckland"),
        ("3 The Strand, Parnell, Auckland", "The Strand", 174.7830, -36.8480, "Auckland"),
        ("14 Valley Road, Mount Eden, Wellington", "Valley Road", 174.7800, -41.2900, "Wellington"),
        ("Lake Pupuke", "", 174.7660, -36.7800, "Auckland"),
        *extra,
    ]
    with open(path, "w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle)
        writer.writerow(["WKT", "address_id", "full_address", "full_road_name", "gd2000_xcoord", "gd2000_ycoord", "territorial_authority"])
        for index, (address, road, lon, lat, authority) in enumerate(rows):
            writer.writerow([f"POINT ({lon} {lat})", index, address, road, lon, lat, authority])


def property_rows(path, rows, header=("Address", "Day", "Week", "Food")):
    with open(path, "w", newline="", encoding="utf-8-sig") as handle:
        writer = csv.writer(handle)
        writer.writerow(header)
        writer.writerows(rows)


class AddressJoin(Workspace):
    def setUp(self):
        super().setUp()
        address_points(self.council / "nz-addresses.csv")
        spec = {"path": self.council / "nz-addresses.csv", "encoding": "utf-8-sig", "where": {},
                "fields": {"address": "full_address", "road": "full_road_name", "lon": "gd2000_xcoord", "lat": "gd2000_ycoord"}}
        self.index, self.counts = build.address_index(spec)

    def place(self, address):
        parts = build.address_parts(address)
        return build.locate(parts, self.index) if parts else None

    def at(self, lon, lat, road):
        return (round(lon * E5), round(lat * E5), road)

    def test_points_outside_the_region_and_without_a_house_number_are_left_out(self):
        self.assertEqual(self.counts["points"], 47)
        self.assertEqual(self.counts["outside the region"], 1)
        self.assertEqual(self.counts["without a house number"], 1)

    def test_abbreviations_postcodes_and_the_city_do_not_matter(self):
        expected = self.at(174.76090, -36.8800, "VALLEY ROAD")
        for address in ("14 Valley Road, Mount Eden, Auckland", "14 Valley Rd, Mount Eden, Auckland 1024",
                        "14 VALLEY RD, MT EDEN, AUCKLAND 1024, New Zealand", "14 Valley Road, Mt Eden Auckland 1024",
                        "14 Valley Road, Auckland 1024", "14 Valley Road", "14 valley rd."):
            with self.subTest(address=address):
                self.assertEqual(self.place(address), expected)

    def test_a_unit_takes_its_own_point_or_its_buildings(self):
        unit = self.at(174.76091, -36.88001, "VALLEY ROAD")
        for address in ("2/14 Valley Road, Mount Eden", "Unit 2, 14 Valley Rd, Mt Eden", "Flat 2 14 Valley Road, Mount Eden",
                        "Unit 2/14 Valley Road, Mount Eden"):
            with self.subTest(address=address):
                self.assertEqual(self.place(address), unit)
        self.assertEqual(self.place("3/16 Valley Road, Mount Eden"), self.at(174.76106, -36.88001, "VALLEY ROAD"))
        # No point for unit 9: the building's own point. No point for the building: one of its units'.
        self.assertEqual(self.place("9/14 Valley Road, Mount Eden"), self.at(174.76090, -36.8800, "VALLEY ROAD"))
        self.assertEqual(self.place("1/20 Valley Road, Mount Eden"), self.at(174.76135, -36.8800, "VALLEY ROAD"))
        self.assertEqual(self.place("12-14 Valley Road, Mount Eden")[:2], self.at(174.76075, -36.8800, "")[:2], "a range takes its first number")

    def test_macrons_and_saint_or_st_do_not_matter(self):
        expected = self.at(174.8400, -36.9500, "MĀNGERE ROAD")
        self.assertEqual(self.place("7 Mangere Road, Otahuhu, Auckland 1062"), expected)
        self.assertEqual(self.place("7 Māngere Rd, Ōtāhuhu"), expected)
        self.assertEqual(self.place("9 Park Ave, St Heliers, Auckland 1071"), self.at(174.8600, -36.8520, "PARK AVENUE"))

    def test_the_same_address_in_two_suburbs_needs_its_suburb(self):
        self.assertEqual(self.place("5 Queen St, Onehunga, Auckland 1061"), self.at(174.7850, -36.9230, "QUEEN STREET"))
        self.assertEqual(self.place("5 Queen Street, Northcote"), self.at(174.7480, -36.8050, "QUEEN STREET"))
        for address in ("5 Queen Street, Auckland 1010", "5 Queen Street", "5 Queen Street, Grey Lynn"):
            with self.subTest(address=address):
                self.assertIn("more than one place", self.place(address))

    def test_an_address_written_without_commas_is_read_every_way_it_could_be(self):
        self.assertEqual(self.place("14 Valley Road Mount Eden Auckland 1024"), self.at(174.76090, -36.8800, "VALLEY ROAD"))
        self.assertEqual(self.place("5 Queen St Onehunga"), self.at(174.7850, -36.9230, "QUEEN STREET"))
        self.assertEqual(self.place("3 The Strand"), self.at(174.7830, -36.8480, "THE STRAND"))
        self.assertIn("no address point", self.place("3 The Strand Parnell"), "no road type marks where the street ends")

    def test_what_is_not_an_address_or_not_in_the_points_has_no_place(self):
        self.assertIsNone(self.place("Lake Pupuke"))
        self.assertIsNone(self.place("Valley Road, Mount Eden"))
        self.assertIsNone(self.place(""))
        self.assertIn("no address point", self.place("99 Valley Road, Mount Eden"))
        self.assertIn("no address point", self.place("14 Valley Street, Mount Eden"))

    def test_only_the_named_council_area_when_the_config_filters(self):
        spec = {"path": self.council / "nz-addresses.csv", "encoding": "utf-8-sig", "where": {"territorial_authority": "Wellington"},
                "fields": {"address": "full_address", "road": "full_road_name", "lon": "gd2000_xcoord", "lat": "gd2000_ycoord"}}
        with self.assertRaises(build.DataChanged) as raised:
            build.address_index(spec)
        self.assertIn("no address points in the Auckland region", str(raised.exception))


def along(lon, lat, count, step=0.00015, dx=1, dy=0):
    """`count` points in stored units, `step` degrees apart (13 m east to west by default)."""
    return [(round((lon + step * dx * i) * E5), round((lat + step * dy * i) * E5)) for i in range(count)]


def group(road, rules, points):
    return {(build.road_key(road), json.dumps(rules, sort_keys=True)): (rules, build.Counter({road.upper(): len(points)}), set(points))}


class Stretches(unittest.TestCase):
    def records(self, groups, gap=200, tolerance=5):
        roads, decoded, counts = build.road_records("collection", groups, gap, tolerance)
        return roads, decoded, counts

    def segments(self, decoded):
        kx, ky = build.metres_per_unit(-36.88)
        return [math.hypot((b[0] - a[0]) * kx, (b[1] - a[1]) * ky) for _, lines in decoded for line in lines for a, b in zip(line, line[1:])]

    def test_one_street_with_two_days_gives_two_stretches(self):
        tuesday, wednesday = along(174.7600, -36.8800, 20), along(174.7630, -36.8800, 20)
        roads, decoded, _ = self.records({**group("Valley Road", TUESDAY_WEEK_1, tuesday), **group("Valley Road", WEDNESDAY_WEEK_2, wednesday)})
        self.assertEqual([(road["road"], len(road["lines"])) for road in roads], [("VALLEY ROAD", 1), ("VALLEY ROAD", 1)])
        self.assertEqual(sorted(json.dumps(road["rules"]) for road in roads), sorted(map(json.dumps, (TUESDAY_WEEK_1, WEDNESDAY_WEEK_2))))
        self.assertEqual({len(line) for _, lines in decoded for line in lines}, {2}, "a straight stretch needs two points")
        first, second = sorted(decoded, key=lambda entry: entry[0]["bbox"][0])
        self.assertLess(first[0]["bbox"][2], second[0]["bbox"][0], "the stretches don't overlap")
        # The app's answer along the street: sure of the day at each end, unsure where it changes.
        self.assertEqual(build.match_road(decoded, 174.7605, -36.8801, "Valley Rd"), (TUESDAY_WEEK_1, False))
        self.assertEqual(build.match_road(decoded, 174.7655, -36.8801, "Valley Road"), (WEDNESDAY_WEEK_2, False))
        self.assertEqual(build.match_road(decoded, 174.76292, -36.8800, "Valley Road"), (TUESDAY_WEEK_1, True))
        self.assertEqual(build.match_road(decoded, 174.76298, -36.8800, "Valley Road"), (WEDNESDAY_WEEK_2, True))
        self.assertIsNone(build.match_road(decoded, 174.7605, -36.8801, "Valley Street"))
        self.assertIsNone(build.match_road(decoded, 174.7605, -36.8801, None))

    def test_streets_of_one_name_far_apart_are_never_joined(self):
        # Two Queen Streets five kilometres apart, collected on the same days.
        points = along(174.7600, -36.8800, 10) + along(174.8160, -36.8800, 10)
        roads, decoded, _ = self.records(group("Queen Street", TUESDAY_WEEK_1, points))
        self.assertEqual((len(roads), len(roads[0]["lines"])), (1, 2))
        self.assertLess(max(self.segments(decoded)), 200)
        self.assertEqual(build.match_road(decoded, 174.7605, -36.8802, "Queen St"), (TUESDAY_WEEK_1, False))
        self.assertEqual(build.match_road(decoded, 174.8165, -36.8802, "Queen St"), (TUESDAY_WEEK_1, False))
        self.assertIsNone(build.match_road(decoded, 174.7880, -36.8800, "Queen St"), "nothing between the two streets")

    def test_no_link_is_longer_than_the_gap(self):
        points = [(17476000, -3688000), (17476000 + 280, -3688000)]  # about 250 m apart
        self.assertEqual(len(build.stretches(points, 200)), 2)
        self.assertEqual(len(build.stretches(points, 300)), 1)
        self.assertEqual(build.stretches([], 200), [])
        self.assertEqual(build.stretches([points[0], points[0]], 200), [[points[0]]])

    def test_a_property_on_its_own_is_a_metre_of_road(self):
        roads, decoded, counts = self.records(group("Lonely Lane", TUESDAY_WEEK_1, [(17476000, -3688000)]))
        self.assertEqual(decode(roads[0]["lines"][0]), [(17476000, -3688000), (17476001, -3688000)])
        self.assertEqual(counts["properties on their own"], 1)
        self.assertEqual(build.match_road(decoded, 174.7601, -36.8801, "Lonely Ln"), (TUESDAY_WEEK_1, False))
        self.assertIsNone(build.match_road(decoded, 174.7620, -36.8800, "Lonely Lane"), "more than 150 m away")

    def test_every_property_stays_beside_its_own_stretch(self):
        # A street round a bend, houses on both sides, and a cul-de-sac off it.
        points = []
        for i in range(40):
            angle = math.radians(90 * i / 39)
            for radius in (0.00150, 0.00185):
                points.append((round((174.7600 + radius * math.cos(angle)) * E5), round((-36.8800 + radius * 0.8 * math.sin(angle)) * E5)))
        points += along(174.7620, -36.8800, 8, dx=0, dy=-1)
        for tolerance in (0, 5, 15):
            roads, decoded, counts = self.records(group("Bend Road", TUESDAY_WEEK_1, points), tolerance=tolerance)
            kx, ky = build.metres_per_unit(-36.88)
            furthest = max(build.metres_to_lines(x, y, decoded[0][1], kx, ky) for x, y in points)
            self.assertLessEqual(furthest, tolerance + 0.5)
            self.assertLess(max(self.segments(decoded)), 200)
            self.assertEqual(counts["points"], len(set(points)))
        self.assertLess(counts["vertices"], len(points) / 2, "simplifying by 15 m drops most points")

    def test_the_same_data_always_gives_the_same_file(self):
        points = along(174.7600, -36.8800, 30) + along(174.7600, -36.8803, 30)
        first = self.records(group("Valley Road", TUESDAY_WEEK_1, points))[0]
        second = self.records(group("Valley Road", TUESDAY_WEEK_1, points[::-1]))[0]
        self.assertEqual(json.dumps(first), json.dumps(second))


class PropertyRows(Workspace):
    def setUp(self):
        super().setUp()
        address_points(self.council / "nz-addresses.csv")
        # Valley Road: numbers 1 to 20 on Tuesday in week 1, 21 to 40 on Wednesday in week 2.
        self.rows = [(f"{number} Valley Rd, Mt Eden, Auckland 1024", "Tuesday" if number <= 20 else "Wednesday", 1 if number <= 20 else 2,
                      "Y" if number <= 20 else "N") for number, _, _ in VALLEY]
        self.rows += [("2/14 Valley Road, Mount Eden", "Tuesday", 1, "Y"), ("7 Mangere Road, Otahuhu", "None", "", "N")]

    def settings(self, **changes):
        settings = config("properties", **changes)
        settings["values"]["week"][""] = None
        return settings

    def test_rows_become_stretches_of_their_roads(self):
        property_rows(self.council / "properties.csv", self.rows)
        report, document, printed = self.run_import(self.settings())
        roads = document["layers"][0]["roads"]
        self.assertEqual([(road["road"], bool(road["rules"])) for road in roads],
                         [("MĀNGERE ROAD", False), ("VALLEY ROAD", True), ("VALLEY ROAD", True)])
        self.assertEqual((report["rows"], report["matched"], report["matchRate"]), (42, 42, 1.0))
        self.assertEqual((report["roads"], report["roadsWithMoreThanOneSetOfDays"], report["withoutDates"]), (2, 1, 1))
        self.assertIn("42 of 42 rows placed on the map (100.0%)", printed)
        decoded = roads_of(document)
        # As the app will ask: Apple's address text and a location a few metres from the house.
        self.assertEqual(build.match_road(decoded, 174.76093, -36.88004, build.street_in("14 Valley Road, Mount Eden, Auckland 1024")), (TUESDAY_WEEK_1, False))
        self.assertEqual(build.match_road(decoded, 174.76282, -36.88028, build.street_in("39 Valley Rd, Mount Eden")), (WEDNESDAY_WEEK_2, False))
        self.assertEqual(build.match_road(decoded, 174.84003, -36.95002, "Māngere Rd"), ([], False), "no collection day: no dates, not a neighbour's")
        self.assertIsNone(build.match_road(decoded, 174.76093, -36.88004, "Valley Street"))

    def test_rows_without_a_place_are_listed_beside_the_report_and_counted(self):
        property_rows(self.council / "properties.csv", self.rows + [("99 Valley Road, Mount Eden", "Tuesday", 1, "Y"), ("Lake Pupuke", "Tuesday", 1, "Y")])
        report, _, printed = self.run_import(self.settings())
        self.assertEqual((report["rows"], report["matched"], report["matchRate"]), (44, 42, 0.9545))
        unmatched = Path(report["unmatchedFile"])
        self.assertEqual(unmatched.parent, self.council.resolve())
        with open(unmatched, newline="", encoding="utf-8") as handle:
            listed = list(csv.reader(handle))
        self.assertEqual(listed[0], ["row", "address", "reason"])
        self.assertEqual([(row[0], row[1]) for row in listed[1:]], [("43", "99 Valley Road, Mount Eden"), ("44", "Lake Pupuke")])
        self.assertIn("; 2 not placed, listed in", printed)
        self.assertEqual(json.loads((self.council / "auckland-import-report.json").read_text(encoding="utf-8")), report)
        self.assertEqual(sorted(path.name for path in self.out.iterdir()), ["collection-area-sources.json", "collection-areas-auckland-council.json"])

    def test_too_few_rows_placed_stops_the_build(self):
        property_rows(self.council / "properties.csv", self.rows + [(f"{number} Nowhere Road, Mount Eden", "Tuesday", 1, "Y") for number in range(1, 4)])
        self.refuses(self.settings(), build.DataChanged, "only 42 of 45 rows could be placed on the map, under the 95% floor")
        self.assertTrue((self.council / "auckland-unmatched.csv").exists(), "the rows are listed even when the build stops")
        lower = self.settings()
        lower["properties"]["minimumMatched"] = 0.9
        self.assertEqual(self.run_import(lower)[0]["matched"], 42)

    def test_the_address_may_be_spread_over_fields(self):
        rows = [("14", "Valley Rd", "Mt Eden", "Tuesday", 1, "Y"), ("16", "Valley Rd", "Mt Eden", "Tuesday", 1, "Y")]
        property_rows(self.council / "properties.csv", rows, header=("No", "Street", "Suburb", "Day", "Week", "Food"))
        settings = self.settings()
        settings["fields"].update({"address": ["No", "Street"], "suburb": "Suburb"})
        report, document, _ = self.run_import(settings)
        self.assertEqual((report["matched"], document["layers"][0]["roads"][0]["road"]), (2, "VALLEY ROAD"))

    def test_rows_with_their_own_coordinates_need_no_address_points(self):
        easting, northing = redfearn(174.7609, -36.8800)
        property_rows(self.council / "properties.csv",
                      [("14 Valley Rd, Mt Eden", "Tuesday", 1, "Y", easting, northing), ("16 Valley Rd, Mt Eden", "Tuesday", 1, "Y", easting + 13, northing),
                       ("18 Valley Rd Mt Eden", "Tuesday", 1, "Y", easting + 26, northing), ("20 Valley Rd, Mt Eden", "Tuesday", 1, "Y", "", "")],
                      header=("Address", "Day", "Week", "Food", "X", "Y"))
        settings = self.settings(properties={"path": "properties.csv", "minimumMatched": 0.5})
        settings["fields"].update({"easting": "X", "northing": "Y"})
        report, document, _ = self.run_import(settings)
        self.assertEqual((report["rows"], report["matched"]), (4, 2))
        road = document["layers"][0]["roads"][0]
        self.assertEqual((road["road"], decode(road["lines"][0])[0]), ("VALLEY ROAD", (17476090, -3688000)))
        with open(report["unmatchedFile"], newline="", encoding="utf-8") as handle:
            reasons = [row[2] for row in csv.reader(handle)][1:]
        self.assertIn("can't tell the street from the suburb", reasons[0])
        self.assertEqual(reasons[1], "no coordinates in the row")

    def test_a_missing_column_or_the_wrong_encoding_stops_the_build(self):
        property_rows(self.council / "properties.csv", [row[:3] for row in self.rows], header=("Address", "Day", "Week"))
        self.refuses(self.settings(), build.DataChanged, "has no column 'Food'")
        (self.council / "properties.csv").write_bytes("Address,Day,Week,Food\n7 Māngere Road,None,,N\n".encode("utf-16"))
        self.refuses(self.settings(), build.DataChanged, "save it as CSV UTF-8")


class CheckedProperties(Workspace):
    def test_a_checked_property_must_match_in_an_area_file(self):
        geojson(self.council / "areas.geojson")
        point = {"lon": IN_TUESDAY[0], "lat": IN_TUESDAY[1], "from": "2027-02-03",
                 "expect": {"rubbish": ["weekly", "2027-02-09"], "recycling": ["fortnightly", "2027-02-16"], "foodScraps": ["weekly", "2027-02-09"]}}
        report, _, printed = self.run_import(config("areas", points=[point]))
        self.assertEqual(report["checkedPoints"], 1)
        self.assertIn("checked property matches council's information: rubbish 2027-02-09, recycling 2027-02-16", printed)
        point["expect"]["recycling"] = ["fortnightly", "2027-02-09"]
        self.refuses(config("areas", points=[point]), build.DataChanged, "recycling is ['fortnightly', '2027-02-16'], council said ['fortnightly', '2027-02-09']")

    def test_a_checked_property_must_match_in_a_road_file(self):
        address_points(self.council / "nz-addresses.csv")
        property_rows(self.council / "properties.csv", [(f"{number} Valley Road, Mount Eden", "Tuesday", 1, "Y") for number, _, _ in VALLEY])
        point = {"lon": 174.76093, "lat": -36.88004, "address": "14 Valley Rd, Mount Eden, Auckland 1024", "from": "2027-01-20",
                 "expect": {"rubbish": ["weekly", "2027-01-26"], "recycling": ["fortnightly", "2027-02-02"]}}
        self.run_import(config("properties", points=[point]))
        self.refuses(config("properties", points=[{**point, "address": "14 Dale Road, Mount Eden"}]), build.DataChanged, "rubbish is None")
        self.refuses(config("properties", points=[{key: value for key, value in point.items() if key != "address"}]), build.ConfigError, "its address")


def swift_lets(source, name):
    """The stored properties of a Swift struct, {name: type}, leaving out those of structs nested in it."""
    start = source.index("{", re.search(r"struct %s\b" % name, source).start())
    depth, body, index = 0, "", start
    while True:
        character = source[index]
        depth += (character == "{") - (character == "}")
        if depth == 0:
            break
        if depth == 1 and character != "{":
            body += character
        index += 1
    return dict(re.findall(r"\blet (\w+): ([^\n]+)", body))


class WrittenFile(Workspace):
    """The file must have exactly the fields the app's decoder reads (AddressScheduleService.swift)."""

    def setUp(self):
        super().setUp()
        self.service = SERVICE.read_text(encoding="utf-8")

    def assertDecodes(self, value, struct_name):
        lets = swift_lets(self.service, struct_name)
        required = {name for name, kind in lets.items() if not kind.strip().endswith("?")}
        self.assertTrue(required <= set(value) <= set(lets), f"{struct_name}: wrote {sorted(value)}, the app reads {sorted(lets)}")

    def check(self, document, kind):
        self.assertEqual(list(document), ["format", "councilId", "source", "validUntil", "layers"])
        self.assertDecodes(document, "File")
        self.assertEqual(document["format"], int(re.search(r"static let format = (\d+)", self.service).group(1)))
        self.assertEqual(set(document["source"]), set(swift_lets(self.service, "Source")))
        self.assertEqual(document["source"], {"publisher": "Auckland Council", "datasets": ["Made-up collection days"],
                                              "url": "https://example.org/auckland-collection-days", "licence": "CC BY 4.0",
                                              "licenceURL": "https://creativecommons.org/licenses/by/4.0/", "retrieved": "2027-01-15"})
        self.assertEqual(document["validUntil"], "2027-06-30")
        bins = set(re.findall(r"^\s+case (\w+)$", (ROOT / "BinDayNZ" / "Models" / "BinType.swift").read_text(encoding="utf-8"), re.M))
        (layer,) = document["layers"]
        self.assertDecodes(layer, "LayerRecord")
        self.assertEqual(set(layer), {"name", kind})
        record_struct, shapes, least = ("AreaRecord", "rings", 4) if kind == "areas" else ("RoadRecord", "lines", 2)
        for record in layer[kind]:
            self.assertEqual(set(record), set(swift_lets(self.service, record_struct)))
            self.assertTrue(len(record["bbox"]) == 4 and all(type(number) is int for number in record["bbox"]))
            for flat in record[shapes]:
                self.assertTrue(len(flat) >= 2 * least and len(flat) % 2 == 0 and all(type(number) is int for number in flat))
                xs, ys = zip(*decode(flat))
                self.assertTrue(record["bbox"][0] <= min(xs) and max(xs) <= record["bbox"][2])
                self.assertTrue(record["bbox"][1] <= min(ys) and max(ys) <= record["bbox"][3])
            for rule in record["rules"]:
                self.assertEqual(set(rule), set(swift_lets(self.service, "Rule")))
                self.assertIn(rule["bin"], bins)
                self.assertIn(rule["frequency"], ("weekly", "fortnightly"))
                self.assertEqual(datetime.date.fromisoformat(rule["anchor"]).isoformat(), rule["anchor"])
                self.assertGreaterEqual(rule["anchor"], TODAY.isoformat())

    def test_an_area_file_has_the_fields_the_app_reads(self):
        geojson(self.council / "areas.geojson")
        document = self.run_import(config("areas"))[1]
        self.check(document, "areas")
        # And the same shape as a file the app already ships.
        shipped = json.loads((RESOURCES / "collection-areas-waimakariri-district-council.json").read_text(encoding="utf-8"))
        self.assertEqual(list(document), list(shipped))
        self.assertEqual(list(document["layers"][0]["areas"][0]), list(shipped["layers"][0]["areas"][0]))
        self.assertEqual(list(document["source"]), list(shipped["source"]))

    def test_a_road_file_has_the_fields_the_app_reads(self):
        address_points(self.council / "nz-addresses.csv")
        property_rows(self.council / "properties.csv", [(f"{number} Valley Road, Mount Eden", "Tuesday", 1, "Y") for number, _, _ in VALLEY])
        document = self.run_import(config("properties"))[1]
        self.check(document, "roads")
        shipped = json.loads((RESOURCES / "collection-areas-gisborne-district-council.json").read_text(encoding="utf-8"))
        self.assertEqual(list(document["layers"][0]["roads"][0]), list(shipped["layers"][0]["roads"][0]))
        self.assertEqual(list(document["layers"][0]), list(shipped["layers"][0]))

    def test_the_file_is_one_compact_line(self):
        geojson(self.council / "areas.geojson")
        self.run_import(config("areas"))
        text = (self.out / "collection-areas-auckland-council.json").read_text(encoding="utf-8")
        self.assertTrue(text.endswith("}\n") and text.count("\n") == 1 and ", " not in text.split('"layers"')[1])


class Manifest(Workspace):
    def setUp(self):
        super().setUp()
        geojson(self.council / "areas.geojson")
        self.shipped = (RESOURCES / "collection-area-sources.json").read_text(encoding="utf-8")
        (self.out / "collection-area-sources.json").write_text(self.shipped, encoding="utf-8")

    def manifest(self):
        return json.loads((self.out / "collection-area-sources.json").read_text(encoding="utf-8"))

    def test_auckland_is_added_and_the_other_sources_are_untouched(self):
        self.run_import(config("areas"))
        sources = self.manifest()
        self.assertEqual(sources[0], {"councilIds": ["auckland-council"], "publisher": "Auckland Council", "datasets": ["Made-up collection days"],
                                      "url": "https://example.org/auckland-collection-days", "licence": "CC BY 4.0",
                                      "licenceURL": "https://creativecommons.org/licenses/by/4.0/", "retrieved": "2027-01-15"})
        self.assertEqual(json.dumps(sources[1:], indent=2, ensure_ascii=False) + "\n", self.shipped)
        self.assertEqual([source["publisher"] for source in sources], sorted(source["publisher"] for source in sources))

    def test_importing_again_replaces_the_entry(self):
        self.run_import(config("areas"))
        self.run_import(config("areas", retrieved="2027-01-18", datasets=["Second file"]))
        mine = [source for source in self.manifest() if "auckland-council" in source["councilIds"]]
        self.assertEqual([(source["retrieved"], source["datasets"]) for source in mine], [("2027-01-18", ["Second file"])])
        self.assertEqual(len(self.manifest()), len(json.loads(self.shipped)) + 1)

    def test_a_manifest_is_started_where_there_is_none(self):
        (self.out / "collection-area-sources.json").unlink()
        self.run_import(config("areas"))
        self.assertEqual([source["councilIds"] for source in self.manifest()], [["auckland-council"]])


class FullBuild(Workspace):
    """A build of the other councils, with their downloads replaced by stand-ins."""

    def run_main(self, *arguments):
        councils = [{"councilId": "b-council", "publisher": "B Council"}, {"councilId": "a-council", "publisher": "A Council"}]

        def stand_in(council, cache, today):
            return {"councilId": council["councilId"], "publisher": council["publisher"], "datasets": ["Areas"], "url": "https://example.org",
                    "licence": "CC BY 4.0", "licenceURL": "https://creativecommons.org/licenses/by/4.0/", "retrieved": today.isoformat()}

        printed, errors = io.StringIO(), io.StringIO()
        with mock.patch.object(build, "OUT", self.out), mock.patch.object(build, "ROOT", self.out.parent), \
                mock.patch.object(build, "COUNCILS", councils), mock.patch.object(build, "build", side_effect=stand_in) as built, \
                mock.patch.object(sys, "argv", ["build-collection-areas.py", *arguments]), \
                contextlib.redirect_stdout(printed), contextlib.redirect_stderr(errors):
            try:
                build.main()
                code = 0
            except SystemExit as stop:
                code = stop.code
        return code, built.call_count, printed.getvalue() + errors.getvalue()

    def publishers(self):
        return [(source["publisher"], source["councilIds"]) for source in json.loads((self.out / "collection-area-sources.json").read_text())]

    def test_without_the_flag_every_council_is_built_and_auckland_is_not(self):
        code, builds, _ = self.run_main("--today", "2027-01-20")
        self.assertEqual((code, builds), (0, 2))
        self.assertEqual(self.publishers(), [("A Council", ["a-council"]), ("B Council", ["b-council"])])
        self.assertEqual(sorted(path.name for path in self.out.iterdir()), ["collection-area-sources.json"])

    def test_with_the_flag_only_auckland_is_built(self):
        geojson(self.council / "areas.geojson")
        (self.council / "config.json").write_text(json.dumps(config("areas")), encoding="utf-8")
        code, builds, printed = self.run_main("--auckland", str(self.council / "config.json"), "--today", "2027-01-20")
        self.assertEqual((code, builds), (0, 0))
        self.assertEqual(self.publishers(), [("Auckland Council", ["auckland-council"])])
        self.assertIn("auckland-council (Auckland Council), from areas.geojson", printed)

    def test_a_full_build_keeps_auckland_credited_once_it_has_been_imported(self):
        geojson(self.council / "areas.geojson")
        self.run_import(config("areas"))
        code, builds, printed = self.run_main("--today", "2027-01-20")
        self.assertEqual((code, builds), (0, 2))
        self.assertEqual(self.publishers(), [("A Council", ["a-council"]), ("Auckland Council", ["auckland-council"]), ("B Council", ["b-council"])])
        self.assertIn("auckland-council: kept as imported on 2027-01-15; the app offers no dates after 2027-06-30", printed)

    def test_a_full_build_stops_when_the_imported_dates_have_run_out(self):
        geojson(self.council / "areas.geojson")
        self.run_import(config("areas"))
        code, builds, printed = self.run_main("--today", "2027-07-01")
        self.assertEqual((code, builds), (1, 0))
        self.assertIn("STOP: auckland-council: the imported file's dates ran out on 2027-06-30", printed)

    def test_a_refused_import_says_why_and_exits_with_an_error(self):
        geojson(self.council / "areas.geojson")
        (self.council / "config.json").write_text(json.dumps(config("areas", week1Monday=None)), encoding="utf-8")
        code, builds, printed = self.run_main("--auckland", str(self.council / "config.json"), "--out", str(self.out))
        self.assertEqual((code, builds), (1, 0))
        self.assertIn("STOP: the config must give week1Monday", printed)
        self.assertEqual(self.run_main("--out", str(self.out))[0], 2, "--out alone is a usage error")


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Convert KMA's official 동네예보 지점 좌표 XLSX to the bundled search catalog."""
import argparse
import csv
import re
from pathlib import Path
from xml.etree import ElementTree
from zipfile import ZipFile

NS = {"s": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
COLUMNS = "BCDEONFG"
HEADERS = ["행정구역코드", "1단계", "2단계", "3단계", "위도(초/100)", "경도(초/100)", "격자 X", "격자 Y"]


def load_rows(source):
    with ZipFile(source) as workbook:
        strings = [
            "".join(node.text or "" for node in item.findall(".//s:t", NS))
            for item in ElementTree.fromstring(workbook.read("xl/sharedStrings.xml"))
        ]
        sheet = ElementTree.fromstring(workbook.read("xl/worksheets/sheet1.xml"))
    for row in sheet.findall(".//s:row", NS):
        values = {}
        for cell in row.findall("s:c", NS):
            value = cell.findtext("s:v", namespaces=NS)
            if value is not None:
                column = re.match(r"[A-Z]+", cell.attrib["r"])[0]
                values[column] = strings[int(value)] if cell.get("t") == "s" else value
        if values:
            yield values


def convert(source, destination):
    rows = load_rows(source)
    headers = next(rows)
    if [headers.get(column) for column in COLUMNS] != HEADERS:
        raise ValueError("Unexpected KMA coordinate workbook columns")
    records = []
    codes = set()
    for row in rows:
        code, province, district, place, latitude, longitude, nx, ny = (
            row.get(column, "").strip() for column in COLUMNS
        )
        if not re.fullmatch(r"[0-9]{10}", code) or not province or code in codes:
            raise ValueError(f"Invalid or duplicate administrative code: {code}")
        if province == "이어도" and float(latitude) == 0 and float(longitude) == 0:
            continue  # The workbook has two sea sites without geographic coordinates.
        if not (32 <= float(latitude) <= 39 and 124 <= float(longitude) <= 133
                and 1 <= int(nx) <= 149 and 1 <= int(ny) <= 253):
            raise ValueError(f"Invalid coordinates: {code}")
        codes.add(code)
        records.append((code, province, district, place, latitude, longitude, nx, ny))
    with destination.open("w", encoding="utf-8", newline="") as output:
        writer = csv.writer(output, delimiter="\t", lineterminator="\n")
        writer.writerows(sorted(records))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument(
        "destination", type=Path, nargs="?",
        default=Path("YeongduWeather/Location/KMAForecastLocations.tsv"),
    )
    options = parser.parse_args()
    convert(options.source, options.destination)

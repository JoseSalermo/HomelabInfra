#!/usr/bin/env python3
"""Create and fill one Immich album per place, from each photo's GPS location.

Immich already turns GPS into City / State / Country (reverse geocoding), but it
has no albums per place, and ImmichFrame can only filter by album. This script
groups every geotagged photo by place and keeps one album per place, so the
slideshow can be pointed at a single place or a handful of places.

How it works:
  1. GET /api/map/markers returns every geotagged asset with its city, state and
     country in one call.
  2. Assets are grouped by place (city, state or country, see --by) and, with
     --per-year (the default), by the year the photo was taken. Years come from
     one more /map/markers call per year, filtered on the photo's date.
  3. Places with fewer than --min-photos assets are skipped.
  4. For each remaining place, the album "<prefix><place>" is created if missing,
     and the place's assets are added to it. Album names look like
     "Place: Spain 2019", or "Place: Spain" with --no-per-year.

Only albums whose description is the marker below are touched, so albums made
by hand are never changed. The script only adds: it never removes assets or
deletes albums. Re-running it is safe and picks up new photos.

It is a dry run unless --apply is given. Only the standard library is used, so
it runs anywhere Python 3.9+ is available, including a python:3-alpine container.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from collections import defaultdict
from pathlib import Path
from typing import Any

MARKER = "Managed by location_albums.py: one album per place, from GPS."
DEFAULT_KEY_FILE = Path(__file__).with_name("location-albums.key")
BATCH_SIZE = 1000  # asset ids per "add to album" request


class ImmichClient:
    """Thin JSON client for the few Immich API calls this script needs."""

    def __init__(self, base_url: str, api_key: str) -> None:
        self.base_url = base_url.rstrip("/") + "/api"
        self.api_key = api_key

    def request(self, method: str, path: str, body: Any = None) -> Any:
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(
            self.base_url + path,
            data=data,
            method=method,
            headers={
                "x-api-key": self.api_key,
                "Accept": "application/json",
                "Content-Type": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                raw = resp.read()
        except urllib.error.HTTPError as err:
            detail = err.read().decode(errors="replace")
            raise SystemExit(f"{method} {path} failed: HTTP {err.code} {detail}") from None
        except urllib.error.URLError as err:
            raise SystemExit(f"Cannot reach {self.base_url}: {err.reason}") from None
        return json.loads(raw) if raw else None

    def map_markers(self, year: int | None = None) -> list[dict[str, Any]]:
        """Every geotagged asset, or only those taken in the given year (UTC)."""
        path = "/map/markers"
        if year is not None:
            query = urllib.parse.urlencode(
                {
                    "fileCreatedAfter": f"{year:04d}-01-01T00:00:00.000Z",
                    "fileCreatedBefore": f"{year + 1:04d}-01-01T00:00:00.000Z",
                }
            )
            path += "?" + query
        return self.request("GET", path)

    def albums(self) -> list[dict[str, Any]]:
        return self.request("GET", "/albums")

    def create_album(self, name: str) -> dict[str, Any]:
        return self.request("POST", "/albums", {"albumName": name, "description": MARKER})

    def add_assets(self, album_id: str, asset_ids: list[str]) -> int:
        """Add assets to an album and return how many were new to it."""
        added = 0
        for start in range(0, len(asset_ids), BATCH_SIZE):
            batch = asset_ids[start : start + BATCH_SIZE]
            results = self.request("PUT", f"/albums/{album_id}/assets", {"ids": batch})
            added += sum(1 for r in results if r.get("success"))
        return added


def place_name(marker: dict[str, Any], by: str) -> str | None:
    """Return the album name part for a marker, or None if it has no such place."""
    city, state, country = (marker.get(k) or "" for k in ("city", "state", "country"))
    if by == "country":
        parts = [country]
    elif by == "state":
        parts = [state, country]
    else:
        parts = [city, country]
    if not parts[0]:
        return None
    return ", ".join(p for p in parts if p)


def years_of(client: ImmichClient, asset_ids: set[str]) -> dict[str, int]:
    """Map each asset id to the year it was taken, one API call per year.

    Walks back from next year until every asset has a year (or 1900), so it
    needs no other API to learn the range of years in the library.
    """
    years: dict[str, int] = {}
    year = dt.date.today().year + 1
    while len(years) < len(asset_ids) and year >= 1900:
        for marker in client.map_markers(year):
            years.setdefault(marker["id"], year)
        year -= 1
    return years


def group_by_place(
    markers: list[dict[str, Any]], by: str, years: dict[str, int] | None = None
) -> dict[str, list[str]]:
    """Group asset ids by place name, plus " <year>" when years are given."""
    places: dict[str, list[str]] = defaultdict(list)
    for marker in markers:
        name = place_name(marker, by)
        if not name:
            continue
        if years is not None:
            year = years.get(marker["id"])
            if year is None:
                continue
            name = f"{name} {year}"
        places[name].append(marker["id"])
    return places


def read_api_key(key_file: Path) -> str:
    key = os.environ.get("IMMICH_API_KEY", "").strip()
    if key:
        return key
    try:
        key = key_file.read_text().strip()
    except FileNotFoundError:
        key = ""
    if not key:
        raise SystemExit(f"No API key: set IMMICH_API_KEY or put the key in {key_file}")
    return key


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument(
        "--url",
        default=os.environ.get("IMMICH_URL", "http://10.5.251.8:2283"),
        help="Immich server URL (default: $IMMICH_URL or %(default)s)",
    )
    parser.add_argument(
        "--key-file",
        type=Path,
        default=DEFAULT_KEY_FILE,
        help="file with the API key, used when $IMMICH_API_KEY is unset (default: %(default)s)",
    )
    parser.add_argument(
        "--by",
        choices=("city", "state", "country"),
        default="country",
        help="how finely to group photos by place (default: %(default)s)",
    )
    parser.add_argument(
        "--per-year",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="one album per place and year, e.g. 'Spain 2019' (default: on)",
    )
    parser.add_argument(
        "--min-photos",
        type=int,
        default=20,
        help="skip places with fewer photos than this (default: %(default)s)",
    )
    parser.add_argument(
        "--prefix",
        default="Place: ",
        help="album name prefix (default: %(default)r)",
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="create albums and add photos; without it, only print the plan",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    client = ImmichClient(args.url, read_api_key(args.key_file))

    markers = client.map_markers()
    years = years_of(client, {m["id"] for m in markers}) if args.per_year else None
    places = group_by_place(markers, args.by, years)
    kept = {name: ids for name, ids in places.items() if len(ids) >= args.min_photos}
    skipped = len(places) - len(kept)

    managed = {
        a["albumName"]: a for a in client.albums() if a.get("description") == MARKER
    }

    grouping = f"{args.by} and year" if args.per_year else args.by
    print(f"{len(markers)} geotagged photos in {len(places)} groups (by {grouping}).")
    if years is not None and len(years) < len(markers):
        print(f"{len(markers) - len(years)} photos have no usable date and are left out.")
    print(
        f"{len(kept)} groups have at least {args.min_photos} photos; "
        f"{skipped} smaller groups are skipped."
    )
    print()

    created = added_total = 0
    for name, ids in sorted(kept.items()):
        album_name = args.prefix + name
        album = managed.get(album_name)
        status = "exists " if album else "new    "
        if args.apply:
            if album is None:
                album = client.create_album(album_name)
                created += 1
            added = client.add_assets(album["id"], ids)
            added_total += added
            print(f"{status} {len(ids):>7}  +{added:<6} {album_name}  {album['id']}")
        else:
            print(f"{status} {len(ids):>7}  {album_name}")

    print()
    if args.apply:
        print(f"Done: {created} albums created, {added_total} photos added.")
    else:
        print("Dry run: nothing changed. Re-run with --apply to create the albums.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

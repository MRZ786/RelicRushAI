#!/usr/bin/env python3
"""Inspect a Rojo-built Roblox place file before it becomes a release artifact."""
from __future__ import annotations

import argparse
from collections import Counter
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

SCRIPT_CLASSES = {"Script", "LocalScript", "ModuleScript"}
REQUIRED = {
    ("ServerScriptService", "RelicRush", "RelicRush"): "Script",
    ("StarterPlayer", "StarterPlayerScripts", "RelicRush", "RelicRush"): "LocalScript",
    ("ReplicatedStorage", "RelicRush", "network", "NetworkUtil"): "ModuleScript",
    ("ReplicatedStorage", "RelicRush", "network", "RemoteRegistry"): "ModuleScript",
    ("ReplicatedStorage", "RelicRush", "definitions", "EconomyConfig"): "ModuleScript",
    ("ServerScriptService", "RelicRush", "services", "ProfileService"): "ModuleScript",
    ("ServerScriptService", "RelicRush", "services", "BaseService"): "ModuleScript",
    ("ServerScriptService", "RelicRush", "world", "WorldBuilder"): "ModuleScript",
    ("ServerScriptService", "RelicRush", "tests", "VerticalSliceTestRunner"): "ModuleScript",
    ("StarterPlayer", "StarterPlayerScripts", "RelicRush", "controllers", "HUDController"): "ModuleScript",
    ("StarterPlayer", "StarterPlayerScripts", "RelicRush", "controllers", "NavigationController"): "ModuleScript",
}


def item_name(item: ET.Element) -> str | None:
    properties = item.find("Properties")
    if properties is None:
        return None
    value = properties.find("string[@name='Name']")
    return value.text if value is not None else None


def walk(item: ET.Element, parent: tuple[str, ...], found: dict[tuple[str, ...], tuple[str, ET.Element]]) -> None:
    name = item_name(item)
    if name:
        path = parent + (name,)
        found[path] = (item.attrib.get("class", ""), item)
        for child in item.findall("Item"):
            walk(child, path, found)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--place-file", required=True, type=Path)
    args = parser.parse_args()

    if not args.place_file.is_file() or args.place_file.stat().st_size < 10_000:
        print(f"[FAIL] Place file missing or suspiciously small: {args.place_file}")
        return 1

    try:
        root = ET.parse(args.place_file).getroot()
    except ET.ParseError as exc:
        print(f"[FAIL] Roblox place XML is invalid: {exc}")
        return 1

    if root.tag != "roblox" or root.attrib.get("version") != "4":
        print("[FAIL] Unexpected Roblox XML root/version.")
        return 1

    found: dict[tuple[str, ...], tuple[str, ET.Element]] = {}
    for top_level in root.findall("Item"):
        walk(top_level, (), found)

    failures: list[str] = []
    classes = Counter()
    for path, (class_name, item) in found.items():
        if class_name not in SCRIPT_CLASSES:
            continue
        classes[class_name] += 1
        properties = item.find("Properties")
        source = properties.find("string[@name='Source']") if properties is not None else None
        if source is None or not (source.text or "").strip():
            failures.append(f"Empty script source: {'/'.join(path)}")

    for path, expected_class in REQUIRED.items():
        actual = found.get(path)
        if actual is None:
            failures.append(f"Missing required instance: {'/'.join(path)}")
        elif actual[0] != expected_class:
            failures.append(
                f"Wrong class for {'/'.join(path)}: expected {expected_class}, got {actual[0]}"
            )

    if classes["Script"] != 1 or classes["LocalScript"] != 1:
        failures.append(
            f"Expected 1 server Script and 1 LocalScript, got "
            f"{classes['Script']} and {classes['LocalScript']}"
        )
    if classes["ModuleScript"] < 46:
        failures.append(f"Expected at least 46 ModuleScripts, got {classes['ModuleScript']}")

    if failures:
        for failure in failures:
            print(f"[FAIL] {failure}")
        return 1

    print(f"[PASS] Roblox XML parses ({args.place_file.stat().st_size:,} bytes)")
    print(f"[PASS] Required server/client/shared hierarchy present ({len(REQUIRED)} path checks)")
    print(
        f"[PASS] Script payloads non-empty: {classes['Script']} Script, "
        f"{classes['LocalScript']} LocalScript, {classes['ModuleScript']} ModuleScripts"
    )
    print("Place artifact inspection passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Combine the four operator resource archives into one selectable package."""

from __future__ import annotations

import argparse
import json
import zipfile
from pathlib import Path


COMPANIES = {
    "danan": "大南",
    "dayou": "大有",
    "dadu": "大都會",
    "dongnan": "東南",
}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source-dir", type=Path, required=True)
    parser.add_argument("--source-version", required=True,
                        help="來源 ZIP 版本，例如 0.05")
    parser.add_argument("--version", required=True,
                        help="整合 ZIP 版本，例如 0.08")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    package_info = {}
    sources = {}
    for company, company_name in COMPANIES.items():
        source = args.source_dir / f"{company}-{args.source_version}.zip"
        if not source.is_file():
            raise FileNotFoundError(source)
        with zipfile.ZipFile(source) as archive:
            routes = json.loads(archive.read("routes.json"))
            audio = json.loads(archive.read("audio.json"))
            manifest = json.loads(archive.read("manifest.json"))
            if not routes or not isinstance(audio, dict):
                raise ValueError(f"Invalid route or audio index in {source.name}")
            package_info[company] = {
                "name": company_name,
                "routeCount": len(routes),
                "stationAudioCount": len(audio),
                "languages": manifest.get("languages", []),
            }
        sources[company] = source

    master_manifest = {
        "formatVersion": 2,
        "packageType": "all-companies",
        "packageVersion": args.version,
        "companyCount": len(COMPANIES),
        "companies": package_info,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(args.output, "w", zipfile.ZIP_DEFLATED, compresslevel=4) as output:
        output.writestr(
            "manifest.json",
            json.dumps(master_manifest, ensure_ascii=False, indent=2).encode("utf-8"),
        )
        for company, source in sources.items():
            with zipfile.ZipFile(source) as archive:
                for item in archive.infolist():
                    if item.is_dir():
                        continue
                    output.writestr(
                        f"{company}/{item.filename}",
                        archive.read(item),
                    )

    with zipfile.ZipFile(args.output) as archive:
        required = [f"{company}/routes.json" for company in COMPANIES]
        if any(name not in archive.namelist() for name in required):
            raise RuntimeError("The combined archive is missing an operator route index")
        print(f"Created {args.output} ({args.output.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()

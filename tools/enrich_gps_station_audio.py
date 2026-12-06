"""Add exactly named raw routedata recordings to the bundled GPS audio index.

Run from the repository root. Without --apply, only print the proposed counts.
"""

import argparse
import csv
import json
import re
import subprocess
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from opencc import OpenCC


ROOT = Path(__file__).resolve().parents[1]
PHONE = ROOT / "flutter_app/assets/phone"
SOURCES = {
    "dadu": ("batch_dadu_large_v3.csv", Path(r"C:\Users\w1048\Desktop\公車LED\報站\大都會巴士王\routedata")),
    "danan": ("batch_danan_large_v3.csv", Path(r"C:\Users\w1048\Desktop\公車LED\報站\大南巴士王\routedata")),
    "dayou": ("batch_dayou_large_v3.csv", Path(r"C:\Users\w1048\Desktop\公車LED\報站\大有巴士王\routedata")),
    "dongnan": ("batch_dongnan_large_v3.csv", Path(r"C:\Users\w1048\Desktop\公車LED\報站\東南巴士王\東南\routedata")),
}
SECONDARY_TRANSCRIPTS = {
    "dadu": "batch_dadu_hinese.csv",
    "danan": "batch_danan_chinese.csv",
    "dayou": "batch_daiyou.csv",
    "dongnan": "batch_dongnan_chinese.csv",
}
LANGUAGES = {"zh": 1, "tw": 2, "hk": 3, "en": 4}
CONVERTER = OpenCC("s2twp")


def normalize(name):
    return re.sub(r"[^A-Za-z0-9\u4e00-\u9fff]", "", CONVERTER.convert(name.replace("台", "臺"))).lower()


def load_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def save_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


def normalized_lookup(mapping, name):
    if name in mapping:
        return mapping[name]
    matches = [value for key, value in mapping.items() if normalize(key) == normalize(name)]
    return matches[0] if len(matches) == 1 else None


def source_files(company, voice, number):
    root = SOURCES[company][1]
    return {
        language: root / f"voice{voice}" / str(folder) / f"voc{number:03}.wav"
        for language, folder in LANGUAGES.items()
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--secondary", action="store_true")
    parser.add_argument("--safe-variants", action="store_true")
    args = parser.parse_args()
    gps_file = PHONE / "gps_stops.json"
    gps = load_json(gps_file)
    aliases = load_json(PHONE / "audio_aliases.json")
    lihao = load_json(PHONE / "audio.json")
    routes = {
        company: load_json(PHONE / f"company_resources/{company}/routes.json")
        for company in SOURCES
    }
    by_route = {
        company: {route["id"]: route for route in items}
        for company, items in routes.items()
    }
    named = {
        company: load_json(PHONE / f"company_resources/{company}/audio.json")
        for company in SOURCES
    }
    transcripts = {}
    short_agreements = {}
    for company, (csv_name, _) in SOURCES.items():
        entries = defaultdict(list)
        primary_short = {}
        secondary_short = {}
        csv_files = [csv_name]
        if args.secondary or args.safe_variants:
            csv_files.append(SECONDARY_TRANSCRIPTS[company])
        for file in csv_files:
            with (ROOT / file).open(encoding="utf-8-sig", newline="") as stream:
              for row in csv.DictReader(stream):
                if row.get("language") != "zh":
                    continue
                name = normalize(row["text"])
                if row.get("voice_number") and row.get("track_number"):
                    voice, number = int(row["voice_number"]), int(row["track_number"])
                else:
                    match = re.search(r"voice(\d+)[\\/]1[\\/]voc(\d+)", row["path"], re.I)
                    if not match:
                        continue
                    voice, number = int(match.group(1)), int(match.group(2))
                if len(name) == 2:
                    (primary_short if file == csv_name else secondary_short)[(voice, number)] = name
                if len(name) < 3:
                    continue
                sources = source_files(company, voice, number)
                if all(path.is_file() and path.stat().st_size > 0 for path in sources.values()):
                    entries[name].append((voice, number))
        transcripts[company] = entries
        agreed = defaultdict(list)
        for (voice, number), name in primary_short.items():
            if secondary_short.get((voice, number)) == name:
                sources = source_files(company, voice, number)
                if all(path.is_file() and path.stat().st_size > 0 for path in sources.values()):
                    agreed[(voice, name)].append((voice, number))
        short_agreements[company] = agreed

    def bundled_exists(path):
        return (PHONE.parent / aliases.get(path, path)).is_file()

    def existing_audio(company, route, way, station_index, station):
        if route and way in route["directions"]:
            items = route["directions"][way].get("stationAudio", [])
            if station_index < len(items):
                if any(bundled_exists(f"phone/company_resources/{company}/audio/{file}") for file in items[station_index].values()):
                    return True
        for candidate in [company, *(other for other in SOURCES if other != company)]:
            entry = normalized_lookup(gps["audio"][candidate], station)
            if not isinstance(entry, dict):
                continue
            for file in entry.values():
                parts = file.split("/")
                file = f"{parts[1]}_{parts[2]}" if len(parts) == 3 and parts[0] == "stations" else file
                if bundled_exists(f"phone/company_resources/{candidate}/audio/{file}"):
                    return True
        file = normalized_lookup(lihao, station)
        return isinstance(file, str) and bundled_exists(f"phone/audio/{file}")

    additions = []
    counts = Counter()
    for gps_route in gps["routes"]:
        company = gps_route["company"]
        route = by_route[company].get(gps_route["id"])
        welcome = re.search(r"welcome-voice(\d+)", route.get("welcomeAudio", "")) if route else None
        route_voice = int(welcome.group(1)) if welcome else None
        for way, direction in gps_route["directions"].items():
            base_counts = Counter(
                normalize(re.sub(r"[（(][^（）()]*[）)]", "", stop["name"]))
                for stop in direction["stations"]
            )
            for index, stop in enumerate(direction["stations"]):
                station = stop["name"]
                if existing_audio(company, route, way, index, station):
                    continue
                normalized = normalize(station)
                if len(normalized) < 2:
                    continue
                same_company = transcripts[company].get(normalized, [])
                same_voice = [item for item in same_company if item[0] == route_voice]
                if same_voice:
                    source_company, candidates, kind = company, same_voice, "same_route_voice"
                elif args.safe_variants and len(normalized) == 2 and route_voice is not None and short_agreements[company].get((route_voice, normalized)):
                    source_company, candidates, kind = company, short_agreements[company][(route_voice, normalized)], "two_character_agreement"
                elif args.safe_variants and route_voice is not None:
                    base = normalize(re.sub(r"[（(][^（）()]*[）)]", "", station))
                    variants = [item for item in transcripts[company].get(base, []) if item[0] == route_voice]
                    if base != normalized and len(base) >= 3 and base_counts[base] == 1 and variants:
                        source_company, candidates, kind = company, variants, "unique_parenthetical_variant"
                    elif same_company:
                        source_company, candidates, kind = company, same_company, "same_company"
                    else:
                        source_company = next((other for other in SOURCES if other != company and normalized in transcripts[other]), None)
                        if source_company is None:
                            continue
                        candidates, kind = transcripts[source_company][normalized], "other_company"
                elif same_company:
                    source_company, candidates, kind = company, same_company, "same_company"
                else:
                    source_company = next((other for other in SOURCES if other != company and normalized in transcripts[other]), None)
                    if source_company is None:
                        continue
                    candidates, kind = transcripts[source_company][normalized], "other_company"
                # Reusing an already bundled track avoids another conversion.
                candidates = sorted(set(candidates), key=lambda pair: (
                    not bundled_exists(f"phone/company_resources/{source_company}/audio/routedata/voice{pair[0]}_1_voc{pair[1]:03}.mp3"),
                    pair[0], pair[1],
                ))
                voice, number = candidates[0]
                additions.append((company, gps_route["id"], way, index, station, source_company, voice, number, kind))
                counts[kind] += 1

    unique_tracks = {(source_company, voice, number) for *_, source_company, voice, number, _ in additions}
    print("additional stop sequences:", dict(counts))
    print("unique four-language tracks:", len(unique_tracks))
    if not args.apply:
        return

    import imageio_ffmpeg
    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    jobs = []
    for source_company, voice, number in sorted(unique_tracks):
        for language, folder in LANGUAGES.items():
            target = PHONE / f"company_resources/{source_company}/audio/routedata/voice{voice}_{folder}_voc{number:03}.mp3"
            if target.is_file() and target.stat().st_size > 0:
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            source = source_files(source_company, voice, number)[language]
            jobs.append((source, target))

    def convert(job):
        source, target = job
        subprocess.run([ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-i", str(source), "-ac", "1", "-ar", "24000", "-b:a", "24k", str(target)], check=True)

    print("converting", len(jobs), "new audio files", flush=True)
    with ThreadPoolExecutor(max_workers=8) as pool:
        for done, _ in enumerate(pool.map(convert, jobs), 1):
            if done % 200 == 0 or done == len(jobs):
                print("converted", done, "/", len(jobs), flush=True)

    for company, route_id, way, index, station, source_company, voice, number, kind in additions:
        entry = {
            language: f"routedata/voice{voice}_{folder}_voc{number:03}.mp3"
            for language, folder in LANGUAGES.items()
        }
        if source_company == company:
            route = by_route[company].get(route_id)
            if route and way in route["directions"]:
                direction = route["directions"][way]
                items = direction.setdefault("stationAudio", [])
                while len(items) <= index:
                    items.append({})
                if not items[index]:
                    items[index] = entry
        existing = normalized_lookup(gps["audio"][source_company], station)
        valid_existing = isinstance(existing, dict) and any(
            bundled_exists(
                f"phone/company_resources/{source_company}/audio/"
                + (f"{parts[1]}_{parts[2]}" if len(parts := file.split("/")) == 3 and parts[0] == "stations" else file)
            )
            for file in (existing.values() if isinstance(existing, dict) else [])
        )
        if not valid_existing:
            gps["audio"][source_company][station] = entry
            named[source_company][station] = entry

    for company, items in routes.items():
        save_json(PHONE / f"company_resources/{company}/routes.json", items)
        save_json(PHONE / f"company_resources/{company}/audio.json", named[company])
    save_json(gps_file, gps)
    print("Applied", len(additions), "station-sequence associations.")


if __name__ == "__main__":
    main()

"""Search Roblox's licensed sound libraries (APM Music via APMOfficial, Roblox, Monstercat)
for candidates for every sound in Config.Sounds plus Footsteps and Stinger.
Writes docs/sfx_candidates.md.

Usage:
  python3 tools/find_sfx.py            # search all keys and write docs/sfx_candidates.md
  python3 tools/find_sfx.py --discover # also print top non-whitelisted creators seen in results
(stdlib only, no login needed)
"""
import argparse
import collections
import json
import sys
import time
import urllib.parse
import urllib.request

# Only clearly official licensed creator accounts belong here.
# Never add random user uploads (they may contain ripped audio).
LICENSED = {"APMOfficial", "Roblox", "Monstercat"}

MAX_PAGES_PER_QUERY = 3
PAGE_SIZE = 60
MAX_ROWS_PER_KEY = 20

# Keys that are normally played as loops (longer tracks preferred) vs short one-shots.
LOOP_KEYS = {"Kolusu", "TVStatic", "Heartbeat", "Ambient", "RadioStatic", "RadioSong", "Rain"}

QUERIES = {
    "Kolusu": [
        "anklet bells",
        "ankle bells",
        "brass bells foley",
        "small bell rattle",
        "metal jingle sfx",
        "sleigh bells single",
        "shaker rattle",
    ],
    "ShelfScrape": [
        "metal scrape sfx",
        "cardboard box drag",
        "box scrape floor",
        "shelf scrape",
        "heavy drag foley",
        "metal slide scrape",
    ],
    "FuseFit": [
        "breaker switch",
        "electrical switch clunk",
        "fuse box switch",
        "heavy switch click",
        "power switch clunk",
        "circuit breaker",
    ],
    "TVStatic": [
        "tv static",
        "television static",
        "white noise static",
        "static noise sfx",
        "pink noise",
        "crt static",
    ],
    "TVOn": [
        "tv turn on",
        "crt power on",
        "television switch",
        "electronic power on",
        "crt hum buzz",
        "switch click buzz",
    ],
    "Heartbeat": [
        "heartbeat",
        "heart beat sfx",
        "heartbeat horror tools",
        "slow heartbeat loop",
    ],
    "Jumpscare": [
        "horror tools impact",
        "horror hit impact",
        "horror stinger",
        "jump scare",
        "terror hit",
        "screech impact",
    ],
    "JumpscareScream": [
        "HORROR SCREAM",
        "horror tools vocal",
        "female scream horror",
        "woman scream",
        "terror scream",
        "screech vocal horror",
    ],
    "DoorCreak": [
        "door creak",
        "creaking door sfx",
        "squeaky door",
        "wooden door creak",
        "hinge squeak",
        "old door open",
    ],
    "Ambient": [
        "horror drone",
        "dark drone",
        "horror ambience",
        "eerie atmosphere",
        "sub bass drone",
        "room tone dark",
    ],
    "LampLight": [
        "match strike",
        "lighting a match",
        "flame ignite",
        "small fire whoosh",
        "temple bell",
        "small brass bell",
    ],
    "Pickup": [
        "item pickup sfx",
        "foley grab",
        "keys rattle",
        "glass clink",
        "metal clink",
        "wooden click",
    ],
    "Whisper": [
        "ghost whisper",
        "whisper horror",
        "creepy whisper",
        "horror tools vocal",
        "whispering sfx",
        "eerie voice",
    ],
    "Banish": [
        "REVERSE NOISE HARD END",
        "HORROR RISER NOISE",
        "horror whoosh reverse",
        "ghost vanish",
        "spirit banish",
        "reverse cymbal horror",
    ],
    "PhoneCamera": [
        "camera shutter",
        "camera click",
        "shutter click",
        "phone beep",
        "digital beep",
        "ui click beep",
    ],
    "StoveClick": [
        "gas stove",
        "gas burner ignite",
        "lighter click",
        "igniter click",
        "spark click",
        "switch click",
    ],
    "MilkBoilOver": [
        "boiling water sfx",
        "liquid sizzle hiss",
        "pan sizzle",
        "steam hiss",
        "boiling over",
        "hissing steam",
    ],
    "CookerWhistle": [
        "pressure cooker whistle",
        "steam whistle",
        "kettle whistle",
        "steam release hiss",
        "whistling kettle",
    ],
    "WindowBang": [
        "window slam",
        "door slam",
        "wood slam",
        "wooden shutter bang",
        "heavy wood impact",
        "wood thud",
    ],
    "ClockChime": [
        "clock chime",
        "grandfather clock strike",
        "clock strike",
        "bell toll",
        "tubular bells",
        "pendulum clock",
    ],
    "TapWater": [
        "tap water running",
        "faucet water",
        "running water sfx",
        "sink water",
        "water pouring",
    ],
    "Splash": [
        "water splash",
        "liquid splash",
        "bucket water spill",
        "puddle splash",
        "wet splash foley",
    ],
    "BooksFall": [
        "books falling",
        "books drop",
        "book thud",
        "paper drop",
        "wood clatter foley",
        "object drop",
    ],
    "RadioStatic": [
        "radio static",
        "radio tuning",
        "am radio static",
        "white noise crackle",
        "electrical static",
        "vinyl crackle",
    ],
    "RadioSong": [
        "vintage radio music",
        "gramophone song",
        "1950s film music",
        "old vinyl vocal",
        "retro indian",
        "nostalgic radio tune",
    ],
    "Thunder": [
        "thunder crack",
        "thunderclap",
        "thunder rumble",
        "thunderstorm sfx",
        "lightning thunder",
    ],
    "Rain": [
        "heavy rain loop",
        "rain ambience",
        "rain storm sfx",
        "rain falling",
        "downpour rain",
    ],
    "IntercomBuzz": [
        "intercom buzzer",
        "door buzzer",
        "electric buzzer",
        "harsh buzz",
        "alarm buzzer",
    ],
    "KnobTurn": [
        "knob click",
        "dial turn click",
        "rotary switch",
        "ratchet click",
        "mechanical click",
    ],
    "Gasp": [
        "female gasp",
        "gasp breath",
        "sharp inhale",
        "breath gasp sfx",
        "panting breath",
    ],
    "HandReach": [
        "cloth rustle",
        "fabric rustle",
        "scratching wood",
        "fingernails scratch",
        "scrape wood foley",
    ],
    "Footsteps": [
        "barefoot footsteps",
        "wet footsteps",
        "footsteps indoor",
        "slow footsteps",
        "water footsteps",
        "footsteps foley",
    ],
    "Stinger": [
        "lonely sting",
        "subtle horror sting",
        "eerie sting",
        "tension sting",
        "suspense sting",
        "creepy chord",
    ],
}

SFX_DESC_HINTS = (
    "sound elements",
    "sound effects",
    "sfx",
    "foley",
    "horror tools",
    "impacts",
    "noises",
    "atmospheres",
    "household",
    "ambience",
)


def classify_audio_type(asset: dict) -> str:
    """Return 'SoundEffect', 'Music', or the raw/inferred audio type string."""
    for field in ("audioType", "assetSubType", "type"):
        val = asset.get(field)
        if isinstance(val, str) and val.strip():
            return val.strip()

    desc_lower = (asset.get("description") or "").lower()
    name_lower = (asset.get("name") or "").lower()
    if any(hint in desc_lower for hint in SFX_DESC_HINTS) or "sfx" in name_lower:
        return "SoundEffect"
    if "genre:" in desc_lower or "library:" in desc_lower:
        return "Music"
    return "Unknown"


def search(query: str, max_pages: int = MAX_PAGES_PER_QUERY) -> list[dict]:
    """Query Roblox Creator Store Audio search API and follow nextPageToken."""
    items: list[dict] = []
    page_token: str | None = None
    seen_tokens: set[str] = set()

    for _ in range(max_pages):
        params = {
            "searchCategoryType": "Audio",
            "query": query,
            "maxPageSize": PAGE_SIZE,
        }
        if page_token:
            params["pageToken"] = page_token
        url = "https://apis.roblox.com/toolbox-service/v2/assets:search?" + urllib.parse.urlencode(params)

        data = None
        for _attempt in range(3):
            try:
                with urllib.request.urlopen(url, timeout=20) as resp:
                    data = json.load(resp)
                break
            except Exception as exc:
                print(f"[warn] query={query!r} failed: {exc}", file=sys.stderr)
                time.sleep(2)
        if not data:
            break

        batch = data.get("creatorStoreAssets") or []
        items.extend(batch)

        next_token = data.get("nextPageToken")
        if not next_token or next_token in seen_tokens or not batch:
            break
        seen_tokens.add(next_token)
        page_token = next_token
        time.sleep(0.3)

    return items


def sort_key(key: str, item: dict) -> tuple:
    """Rank SoundEffect above Music/Unknown and prefer appropriate durations."""
    audio_type = item["audio_type"]
    type_rank = 0 if audio_type == "SoundEffect" else (1 if audio_type == "Unknown" else 2)
    dur = item["duration"]
    if key in LOOP_KEYS:
        # Loops prefer >= 10 s (except Kolusu which can be a short 2-8 s loopable jingle)
        if key == "Kolusu":
            dur_penalty = 0 if (dur is not None and 1 <= dur <= 15) else 1
        else:
            dur_penalty = 0 if (dur is not None and dur >= 15) else 1
    else:
        # One-shots prefer <= 8 s
        dur_penalty = 0 if (dur is not None and 0 < dur <= 8) else 1
    return (type_rank, dur_penalty, item["order"])


def main() -> int:
    parser = argparse.ArgumentParser(description="Search licensed Roblox audio candidates.")
    parser.add_argument(
        "--discover",
        action="store_true",
        help="Print top non-whitelisted creator accounts encountered during search.",
    )
    parser.add_argument(
        "--pages",
        type=int,
        default=MAX_PAGES_PER_QUERY,
        help=f"Max pages per query (default {MAX_PAGES_PER_QUERY}).",
    )
    args = parser.parse_args()

    out = [
        "# Licensed SFX candidates (APMOfficial / Roblox / Monstercat)\n",
        "Generated by `tools/find_sfx.py`. Free, licensed for any Roblox experience.\n",
    ]
    other_creators: collections.Counter[str] = collections.Counter()
    creator_samples: dict[str, list[str]] = collections.defaultdict(list)

    for key, qs in QUERIES.items():
        seen: set[int] = set()
        candidates: list[dict] = []
        order = 0

        for q in qs:
            for entry in search(q, max_pages=args.pages):
                creator = entry.get("creator") or {}
                asset = entry.get("asset") or {}
                cname = creator.get("name") or ""
                aid = asset.get("id")
                if not aid:
                    continue
                if cname not in LICENSED:
                    if cname:
                        other_creators[cname] += 1
                        if len(creator_samples[cname]) < 3:
                            creator_samples[cname].append(f"{asset.get('name')} ({aid})")
                    continue
                if aid in seen:
                    continue
                seen.add(aid)

                dur = asset.get("durationSeconds")
                audio_type = classify_audio_type(asset)
                desc = " ".join((asset.get("description") or "").split())[:140]
                candidates.append(
                    {
                        "id": aid,
                        "name": asset.get("name") or "",
                        "duration": dur,
                        "audio_type": audio_type,
                        "creator": cname,
                        "desc": desc,
                        "order": order,
                    }
                )
                order += 1
            time.sleep(0.35)

        candidates.sort(key=lambda item: sort_key(key, item))
        out.append(f"\n## {key}  (queries: {', '.join(qs)})\n")
        if candidates:
            for item in candidates[:MAX_ROWS_PER_KEY]:
                dur_str = f"{item['duration']} s" if item["duration"] is not None else "? s"
                out.append(
                    f"- {item['id']} | {item['name']} | {dur_str} | {item['audio_type']} | {item['creator']} | {item['desc']}"
                )
        else:
            out.append("- (no licensed match: try other words)")

    with open("docs/sfx_candidates.md", "w", encoding="utf-8") as fh:
        fh.write("\n".join(out) + "\n")
    print("wrote docs/sfx_candidates.md")

    if args.discover:
        print("\nTop non-whitelisted creators seen (verify official status before adding to LICENSED):")
        for cname, count in other_creators.most_common(25):
            samples = "; ".join(creator_samples[cname])
            print(f"  {cname} ({count} hits): {samples}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

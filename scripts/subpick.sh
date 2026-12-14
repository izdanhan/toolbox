#!$HOME/.local/share/pipx/venvs/subliminal/bin/python
import argparse
import sys
from pathlib import Path
from babelfish import Language
from subliminal import scan_video, save_subtitles, compute_score
from subliminal.core import ProviderPool

parser = argparse.ArgumentParser(description="Interactive terminal subtitle downloader")
parser.add_argument("video_file", help="Path to the video file")
parser.add_argument("languages", nargs="*", default=["fin", "eng"], help="Language codes (default: fin eng)")
parser.add_argument("--limit", type=int, default=16, help="Max results per language (default: 16, 0 for unlimited)")
args = parser.parse_args()

video_path = Path(args.video_file).expanduser().resolve()
if not video_path.is_file():
    print(f"Error: File not found: {video_path}")
    sys.exit(1)

languages = {Language(code) for code in args.languages}

print(f"Scanning: {video_path.name}")
video = scan_video(str(video_path))

print(f"Searching providers for: {', '.join(args.languages)}...")
with ProviderPool() as pool:
    subtitles = pool.list_subtitles(video, languages)

if not subtitles:
    print("No subtitles found.")
    sys.exit(0)

all_scored = sorted(
    [(compute_score(s, video), s) for s in subtitles],
    key=lambda x: x[0],
    reverse=True,
)

if args.limit > 0:
    per_lang_counts = {}
    scored = []
    for item in all_scored:
        lang_key = str(item[1].language)
        count = per_lang_counts.get(lang_key, 0)
        if count < args.limit:
            scored.append(item)
            per_lang_counts[lang_key] = count + 1
else:
    scored = all_scored

print("\nAvailable subtitles:")
print(f"{'#':<4} {'Lang':<6} {'Score':<7} {'Provider':<16} {'Release / Info'}")
print("-" * 80)

for idx, (score, sub) in enumerate(scored, start=1):
    # Extract the most descriptive release string available across different providers
    release = (
        getattr(sub, "release", None)
        or getattr(sub, "info", None)
        or getattr(sub, "filename", None)
        or str(sub.id)
    )
    print(f"{idx:<4} {str(sub.language):<6} {score:<7} {sub.provider_name:<16} {release}")

print("-" * 80)
choice = input("Enter number(s) to download (e.g. 1 or 1,2) or q to quit: ").strip()

if not choice or choice.lower() == "q":
    sys.exit(0)

selected_subs = []
for part in choice.split(","):
    part = part.strip()
    if part.isdigit():
        i = int(part) - 1
        if 0 <= i < len(scored):
            selected_subs.append(scored[i][1])

if not selected_subs:
    print("Invalid selection.")
    sys.exit(1)

with ProviderPool() as pool:
    for sub in selected_subs:
        print(f"Downloading [{sub.language}] from {sub.provider_name}...")
        pool.download_subtitle(sub)

saved = save_subtitles(video, selected_subs)
for s in saved:
    print(f"Saved: {video_path.parent / s.get_path(video)}")

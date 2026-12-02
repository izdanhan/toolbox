
# subpick — Interactive Terminal Subtitle Downloader

A lightweight CLI wrapper around [Subliminal](https://github.com/Diaoul/subliminal) that lists all available subtitles with their language, match score, provider, and release name—letting you pick the exact release that matches your video file instead of blindly downloading a mismatched or out-of-sync subtitle.

---

## Requirements

* **Python 3.9+** (uses `pipx` to isolate dependencies and comply with PEP 668 `externally-managed-environment` restrictions on modern Ubuntu/Fedora)
* **pipx**
* **subliminal** (installed inside a `pipx` virtual environment)

---

## 1. Install Dependencies & Subliminal

### Ubuntu / Linux Mint / Debian

```bash
sudo apt update
sudo apt install -y python3 python3-venv pipx
pipx ensurepath
pipx install subliminal

```

### Fedora

```bash
sudo dnf install -y python3 pipx
pipx ensurepath
pipx install subliminal

```

Reload your shell configuration so `~/.local/bin` is in your `$PATH`:

```bash
source ~/.bashrc   # or source ~/.zshrc

```

Verify the installation:

```bash
subliminal --version

```

---

## 2. Install `subpick`

Create `~/.local/bin/subpick` using the `pipx` virtual environment's Python interpreter so it has direct access to `subliminal` and `babelfish`:

```bash
mkdir -p ~/.local/bin

cat << 'EOF' > ~/.local/bin/subpick
#!/usr/bin/env bash
"true" '''\'
exec "$HOME/.local/share/pipx/venvs/subliminal/bin/python" "$0" "$@"
'''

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

EOF

chmod +x ~/.local/bin/subpick

```

> **Note on the shebang:** Using `exec "$HOME/.local/share/pipx/venvs/subliminal/bin/python" "$0" "$@"` avoids hardcoding `/home/<username>/`, making the script portable across machines and users.

---

## 3. Usage

Search with default languages (`fin` and `eng`):

```bash
subpick "/path/to/Movie.2025.1080p.WEB-DL.mkv"

```

Search for specific ISO 639-2/B language codes:

```bash
subpick "/path/to/Movie.2025.1080p.WEB-DL.mkv" fin
subpick "/path/to/Movie.2025.1080p.WEB-DL.mkv" eng swe

```

### Example Output

```text
Scanning: Movie.2025.1080p.WEB-DL.mkv
Searching providers for: fin, eng...

Available subtitles:
#    Lang   Score   Provider         Release / Info
--------------------------------------------------------------------------------
1    fin    345     opensubtitles    Movie.2025.1080p.WEB-DL.DDP5.1.H.264-GROUP
2    fin    210     opensubtitles    Movie.2025.720p.BluRay.x264-OTHER
3    eng    359     podnapisi        Movie.2025.1080p.WEB-DL.DDP5.1.H.264-GROUP
--------------------------------------------------------------------------------
Enter number(s) to download (e.g. 1 or 1,2) or q to quit: 1,3
Downloading [fin] from opensubtitles...
Downloading [eng] from podnapisi...
Saved: /path/to/Movie.2025.1080p.WEB-DL.fi.srt
Saved: /path/to/Movie.2025.1080p.WEB-DL.en.srt

```

---

## Updating & Uninstalling

Update `subliminal` inside `pipx`:

```bash
pipx upgrade subliminal

```

Remove everything:

```bash
pipx uninstall subliminal
rm -f ~/.local/bin/subpick

```

```

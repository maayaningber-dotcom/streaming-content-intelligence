"""Daily TMDB ingestion: trending lists and watch providers, saved as raw JSON."""

import json
import os
import time
from datetime import datetime, timezone
from pathlib import Path

import requests
from dotenv import load_dotenv

BASE_URL = "https://api.themoviedb.org/3"
PAGES = 5
TRENDING_LISTS = [
    ("tv", "day"),
    ("tv", "week"),
    ("movie", "day"),
    ("movie", "week"),
]
COUNTRIES = ["IL", "US"]
REQUEST_DELAY_SECONDS = 0.1
REQUEST_TIMEOUT_SECONDS = 30

# Repo root = one level above this file's folder, so the script works from any directory
REPO_ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = REPO_ROOT / "data" / "raw"


def get_headers():
    """Read the TMDB token from the environment and build request headers."""
    load_dotenv()  # loads .env locally; on GitHub Actions the variable is already set
    token = os.getenv("TMDB_READ_ACCESS_TOKEN")
    if token is None:
        raise RuntimeError("TMDB_READ_ACCESS_TOKEN is not set")
    return {
        "Authorization": f"Bearer {token}",
        "accept": "application/json",
    }


def fetch_trending(media_type, window, headers):
    """Fetch PAGES pages of one trending list. Returns the full page responses, as returned."""
    url = f"{BASE_URL}/trending/{media_type}/{window}"
    pages = []
    for page in range(1, PAGES + 1):
        response = requests.get(
            url, headers=headers, params={"page": page}, timeout=REQUEST_TIMEOUT_SECONDS
        )
        response.raise_for_status()
        pages.append(response.json())
        time.sleep(REQUEST_DELAY_SECONDS)
    return pages


def fetch_providers(media_type, title_id, headers):
    """Fetch watch providers for one title, keeping only COUNTRIES."""
    url = f"{BASE_URL}/{media_type}/{title_id}/watch/providers"
    response = requests.get(url, headers=headers, timeout=REQUEST_TIMEOUT_SECONDS)
    response.raise_for_status()
    data = response.json()

    all_countries = data.get("results", {})
    data["results"] = {c: all_countries[c] for c in COUNTRIES if c in all_countries}
    # TV and movie ids are separate id spaces, so the type is part of the key
    data["media_type"] = media_type
    return data


def save_json(data, path):
    """Write data to path as JSON, creating parent folders if needed."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False)


def main():
    snapshot_date = datetime.now(timezone.utc).date().isoformat()
    headers = get_headers()
    print(f"Snapshot date (UTC): {snapshot_date}")

    # 1. Trending lists
    titles = set()
    for media_type, window in TRENDING_LISTS:
        pages = fetch_trending(media_type, window, headers)
        path = RAW_DIR / "trending" / f"dt={snapshot_date}" / f"{media_type}_{window}.json"
        save_json(pages, path)

        for page in pages:
            for title in page["results"]:
                titles.add((media_type, title["id"]))
        print(f"Saved {media_type}_{window}: {len(pages)} pages")

    # 2. Watch providers for every unique title seen today
    providers = []
    for media_type, title_id in sorted(titles):
        providers.append(fetch_providers(media_type, title_id, headers))
        time.sleep(REQUEST_DELAY_SECONDS)

    path = RAW_DIR / "watch_providers" / f"dt={snapshot_date}" / "providers.json"
    save_json(providers, path)
    print(f"Saved providers for {len(providers)} titles")


if __name__ == "__main__":
    main()
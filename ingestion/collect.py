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

# Retries: transient errors (rate limit, server errors, network) are retried with
# exponential backoff; permanent errors (401, 404, ...) fail immediately
MAX_ATTEMPTS = 4
BACKOFF_BASE_SECONDS = 1
MAX_WAIT_SECONDS = 60
RETRYABLE_STATUS_CODES = {429, 500, 502, 503, 504}
PROGRESS_EVERY = 50

# Repo root = one level above this file's folder, so the script works from any directory
REPO_ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = REPO_ROOT / "data" / "raw"


def get_headers():
    """Read the TMDB token from the environment and build request headers."""
    load_dotenv()  # loads .env locally; on GitHub Actions the variable is already set
    token = os.getenv("TMDB_READ_ACCESS_TOKEN")
    if not token:  # catches both a missing and an empty variable
        raise RuntimeError("TMDB_READ_ACCESS_TOKEN is not set or empty")
    return {
        "Authorization": f"Bearer {token}",
        "accept": "application/json",
    }


def backoff_seconds(attempt, response=None):
    """Seconds to wait before the next attempt: the server's Retry-After if given, else exponential."""
    wait = BACKOFF_BASE_SECONDS * 2 ** (attempt - 1)  # 1, 2, 4, ...
    if response is not None:
        retry_after = response.headers.get("Retry-After", "")
        if retry_after.isdigit():
            wait = int(retry_after)
    return min(wait, MAX_WAIT_SECONDS)


def get_json(url, headers, params=None):
    """GET a URL and return the parsed JSON, retrying transient errors up to MAX_ATTEMPTS times."""
    for attempt in range(1, MAX_ATTEMPTS + 1):
        try:
            response = requests.get(
                url, headers=headers, params=params, timeout=REQUEST_TIMEOUT_SECONDS
            )
        except (requests.ConnectionError, requests.Timeout) as error:
            if attempt == MAX_ATTEMPTS:
                raise
            reason = type(error).__name__
            wait = backoff_seconds(attempt)
        else:
            # Success, a permanent error, or out of attempts: stop here
            if response.status_code not in RETRYABLE_STATUS_CODES or attempt == MAX_ATTEMPTS:
                response.raise_for_status()
                return response.json()
            reason = f"HTTP {response.status_code}"
            wait = backoff_seconds(attempt, response)

        print(f"  {reason} on {url} (attempt {attempt}/{MAX_ATTEMPTS}), retrying in {wait}s")
        time.sleep(wait)


def fetch_trending(media_type, window, headers):
    """Fetch PAGES pages of one trending list. Returns the full page responses, as returned."""
    url = f"{BASE_URL}/trending/{media_type}/{window}"
    pages = []
    for page in range(1, PAGES + 1):
        pages.append(get_json(url, headers, {"page": page}))
        time.sleep(REQUEST_DELAY_SECONDS)
    return pages


def fetch_providers(media_type, title_id, headers):
    """Fetch watch providers for one title, keeping only COUNTRIES."""
    url = f"{BASE_URL}/{media_type}/{title_id}/watch/providers"
    data = get_json(url, headers)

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


def load_tracked_titles():
    """Return every (media_type, id) that ever appeared in a saved trending file."""
    titles = set()
    for path in (RAW_DIR / "trending").glob("dt=*/*.json"):
        media_type = path.stem.split("_")[0]  # "tv_day" -> "tv"
        with open(path, encoding="utf-8") as f:
            pages = json.load(f)
        for page in pages:
            for title in page["results"]:
                # TV and movie ids are separate id spaces, so the type is part of the key
                titles.add((media_type, title["id"]))
    return titles


def main():
    snapshot_date = datetime.now(timezone.utc).date().isoformat()
    headers = get_headers()
    print(f"Snapshot date (UTC): {snapshot_date}")

    # 1. Trending lists
    for media_type, window in TRENDING_LISTS:
        pages = fetch_trending(media_type, window, headers)
        path = RAW_DIR / "trending" / f"dt={snapshot_date}" / f"{media_type}_{window}.json"
        save_json(pages, path)
        print(f"Saved {media_type}_{window}: {len(pages)} pages")

    # 2. Watch providers for every title ever seen in trending, including today's (saved above)
    titles = load_tracked_titles()
    providers = []
    not_found = 0
    total = len(titles)
    print(f"Fetching providers for {total} tracked titles")
    for i, (media_type, title_id) in enumerate(sorted(titles), start=1):
        try:
            providers.append(fetch_providers(media_type, title_id, headers))
        except requests.HTTPError as error:
            # A title deleted from TMDB would otherwise fail every future run
            if error.response.status_code != 404:
                raise
            not_found += 1
            print(f"  WARNING: {media_type} {title_id} not found (404), skipped")
        time.sleep(REQUEST_DELAY_SECONDS)
        if i % PROGRESS_EVERY == 0 or i == total:
            print(f"  providers: {i}/{total}")

    path = RAW_DIR / "watch_providers" / f"dt={snapshot_date}" / "providers.json"
    save_json(providers, path)
    print(f"Saved providers for {len(providers)} titles ({not_found} not found)")


if __name__ == "__main__":
    main()
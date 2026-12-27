# Decisions log

Every significant technical decision, with the reason and the alternatives that were rejected.
Evidence for each decision is in `notebooks/01_explore_tmdb_api.ipynb` unless stated otherwise.

---

## D1. Countries: collect only `IL` and `US`

**Date:** 2026-12-15
**Decision:** Watch providers are filtered to `IL` and `US` at ingestion; other countries are not stored.
**Why:**
- The business scenario is a streaming service in Israel, with the US as the most complete reference market.
- One title returns ~134 countries. Storing all of them every day would grow the repo fast for data no question uses.
**Evidence (Task 4, 20 trending TV titles):** `US` 16/20 titles have data, `IL` 12/20, and `IL` coverage was a strict subset of `US`.
**Consequences:** `IL` data looks thinner than `US`. It is not yet known whether this reflects real availability or gaps in JustWatch coverage → stated as a limitation.

## D2. Demand source: TMDB trending selects titles, `popularity` measures demand

**Date:** 2026-12-15
**Decision:**
- TMDB trending defines the **set of titles** analysed (which titles count as "in demand").
- The `popularity` field is the **demand measure**. TMDB's trending rank is stored but not treated as a precise measure.
- TMDB is the only demand source in version 1.0.
**Why:**
- The trending formula is not documented by TMDB, and its order does not follow `popularity`.
- `popularity` is documented (TMDB developer docs, "Popularity & Trending"): daily votes, views, favourites and watchlist adds, total votes, release date (TV: next/last episode air date), and the previous day's score.
- No free public source measures actual viewing across all platforms. Every alternative is also a proxy for its own audience.
**Rejected:**
- Trakt trending: closer to actual watching, but still biased to Trakt's users, and a second source to maintain.
- Netflix Top 10: real views, but only Netflix titles (biased by design for a cross-platform question), weekly, no TMDB ids.
**Consequences / limitations (README):**
- `popularity` reflects activity on TMDB, not views. Never present it as "views".
- It includes the previous day's score, so it is smoothed: real changes appear gradually, and a sharp jump is a meaningful event.
- TV shows get a boost around episode air dates, so part of a rise is the release schedule, not audience interest.
- TMDB's audience skews the list (many anime and Asian dramas in the top 100).
**Possible extension after 1.0:** Netflix Top 10 as a validation layer: how well does TMDB demand agree with actual views on Netflix titles? Its history is downloadable, so nothing is lost by waiting.

## D3. Trending lists: TV and movies, `day` and `week`

**Date:** 2026-12-15
**Decision:** Collect 4 trending lists every day: `trending/tv/day`, `trending/tv/week`, `trending/movie/day`, `trending/movie/week`.
**Why:**
- `month` does not exist; the endpoint accepts only `day` and `week`.
- `day` is an independent daily measurement (good for trends, question 6). `week` is smoother and matches question 1 ("trending this week"). Collecting daily `week` values overlap by 6 days.
- Both cost only a few extra calls per day, and trending history cannot be fetched retroactively. Which window answers which question is decided at the modeling stage.
- Movies are needed for question 5 (theatrical → streaming).
**Consequences:** `day` brings more distinct titles, so any list of tracked titles grows faster.
**Note:** Movie endpoints behave like TV, with different field names. Verified on 2026-12-24 (206 movies).

## D4. Pagination: 5 pages per list, deduplicate in staging

**Date:** 2026-12-15
**Decision:** Collect pages 1–5 of each trending list (~95 unique titles per list per day). Store duplicates in raw as returned; deduplicate in staging (one row per list × day × title, `rank` = first position seen).
**Why:**
- `total_pages` = 500 (10,000 titles, most likely an API cap), so a cutoff is required.
- Pages 1–5 of `trending/tv/week` returned 100 rows but 95 unique ids. Duplicates were on adjacent pages with identical `popularity`: the order shifts between requests, the data does not.
- No natural point where titles stop being meaningful (page 5 still has well-known titles), so the cutoff is a business choice.
**Rejected:**
- 1 page: 20 titles, each worth 5% of a platform's share → too noisy.
- 6 pages to reach exactly 100: precision no question needs.
- 10 pages: doubles provider calls with no question that requires it.
- A `popularity` threshold: the ranking is not by `popularity`, so the set would change meaning day to day.
**Consequences:**
- `rank` is approximate and can shift by a few places with no real change.
- ~5 titles in the top 100 are missing on any given day, unknowably which.
- Stage 4 test: unique titles per list per day.

## D5. Raw layer: store responses as returned

**Date:** 2026-12-15
**Decision:** Ingestion stores API responses as they arrive (only `IL`/`US` filtering for providers). All cleaning, deduplication and flattening happen in dbt.
**Why:** If a transformation is wrong, it can be fixed and re-run on the original data. Raw is the evidence of what the API returned (e.g. the pagination duplicates).
**Format:** JSON exactly as returned, one file per trending list per day and one providers file per day:
- `data/raw/trending/dt=YYYY-MM-DD/{tv|movie}_{day|week}.json` (all 5 pages)
- `data/raw/watch_providers/dt=YYYY-MM-DD/providers.json`

**Why JSON, not Parquet (the original plan):** the response structure changes day to day (`ads` disappeared, `free` appeared). JSON stores any shape without a schema, so all handling of structure changes lives in one place (dbt). With Parquet, a schema must be fixed at ingestion and breaks or silently drops fields when the shape changes. DuckDB reads JSON directly (`read_json`).
**Trade-off:** larger files than Parquet. Size stays small because providers are filtered to `IL`/`US`; if the repo grows, switch to `.json.gz` without changing anything else.

## D6. Order of work: minimal daily collection before finishing exploration

**Date:** 2026-12-15
**Decision:** Build a minimal daily collector (trending + watch providers, raw files, GitHub Actions) first, then finish Stage 0 (movies, title details, release dates), then harden Stage 1 (retries, rate limit).
**Why:**
- Trending and availability cannot be fetched retroactively; every day without collection is lost.
- Storing raw responses does not require understanding their structure, so the collector does not depend on the remaining exploration.
- Release dates and most title details can be fetched at any time.
**Consequences:** Until retries are added, a failed run loses that day (GitHub emails on failure).

---

## D7. Availability tracking: every title ever seen in trending

**Date:** 2026-12-22
**Decision:** Every day, check watch providers for every title that ever appeared in a saved trending file, not only today's trending titles. The list is rebuilt on each run from `data/raw/trending/`.
**Why:**
- Questions 4 (platform moves) and 5 (theatrical → streaming) need the same title followed over time, including after it stops trending.
- Availability history cannot be fetched retroactively. Extra tracking can be stopped at any time; missed days cannot be recovered.
- Raw files are the only state, so there is no separate tracking list that can go out of sync.
**Evidence (raw data, 2026-12-15 to 2026-12-22):** 416 titles seen in 8 days, of which 194 (47%) were no longer trending on the last day and had stopped being checked.
**Rejected:**
- Today's trending titles only (the original collector): leaves gaps in questions 4 and 5.
- Titles seen in the last 90 days: bounded size, but an arbitrary cutoff can end tracking just before a title reaches streaming.
**Consequences:**
- The list only grows (15-20 new titles per day at the time of the decision). Revisit at 1,500 titles.
- A title that returns 404 is skipped with a warning, otherwise one title deleted from TMDB would fail every run. Any other error still stops the run.
- Titles that left trending before 2026-12-22 have a gap in their availability history.
- `providers.json` now includes titles that are not trending that day, so questions about current demand must join to that day's trending list.

---

## D8. Title details and release dates: refreshed weekly per title

**Date:** 2026-12-24
**Decision:** Collect details for every tracked title, plus `release_dates` for movies (`IL`/`US` only). Each run fetches only titles with no saved details or whose latest copy is at least 7 days old. Stored in `data/raw/title_details/dt=YYYY-MM-DD/details.json`.
**Why:**
- Question 5 needs a theatrical date per country. `release_dates` also reaches back before collection started, and its `note` field sometimes names the platform.
- Details change slowly (`status`, seasons, episodes, moved dates), so a weekly copy is enough history for the SCD2 snapshot.
- Refreshing by age instead of on a fixed weekday means a failed run is caught up by the next one.
**Evidence (206 movies, 2026-12-24):** theatrical date in `IL` for 42% and in `US` for 60%; digital date in `IL` for 20% and in `US` for 65%.
**Rejected:**
- Every day: doubles the calls for data that rarely changes.
- Once per title: no history, so new seasons and moved dates would be missed.
**Consequences:**
- A day's details file holds only the titles refreshed that day. The current version of a title is its latest row across all days.
- A change is dated to the refresh that saw it, so up to 7 days late.
- Most titles were first fetched on the same day, so one run a week is about twice as long.
- Details run last, and the workflow commits whatever was saved even if a step fails, so a details failure cannot lose that day's availability. The run is still marked as failed.

---

## D9. dbt staging: structure and conventions

**Date:** 2026-12-27
**Decision:**
- Sources read the raw JSON files directly. Nested fields stay `JSON` in the source and are typed in staging.
- Staging models are materialized as **tables**, not views.
- Availability is split into two models: `stg_tmdb__availability_checks` (every title checked that day) and `stg_tmdb__watch_providers` (one row per offer).
- Every model has a `title_key` (`media_type-id`, e.g. `movie-550`), so joins and tests use one column.
- Title details leave out `popularity` and votes.
**Why:**
- The API adds and drops keys, so a fixed schema at the source would break or lose data. Availability types are read dynamically, and an `accepted_values` test fails when a new one appears.
- A view would parse all JSON files again for every test and downstream model, and that cost grows daily.
- 140 of 505 titles checked on 2026-12-26 had no offers in IL or US, so they have no offer rows. Without the checks model, "not available" and "not checked that day" look the same, and titles that were not checked before D7 would create false exits in question 4.
- `popularity` changes daily, so in title details it would make every refresh a new SCD2 version. It is already in trending.
**Rejected:**
- Views (the usual dbt default for staging): right when the source is a database table, wasteful when it is JSON files.
- The `dbt_utils` package: only one test was needed from it (unique combination of columns), written here in a few lines. Revisit if more is needed.
**Verification:** all 6 models matched an independent count in Python over the raw files (2026-12-15 to 2026-12-26).

---

## Open decisions

- **"No availability data" vs "not available":** how many days after `first_air_date` / release before missing data counts as a problem (Stage 4 test).

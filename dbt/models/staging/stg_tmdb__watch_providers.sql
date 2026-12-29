-- Grain: one row per snapshot_date x title x country x availability_type x provider
-- Titles with no availability have no rows here

-- 1. One row per title x country. The country is a JSON key, e.g. {"IL": {...}, "US": {...}}
WITH countries AS (
    SELECT
        dt AS snapshot_date,
        media_type,
        id AS title_id,
        results,
        unnest(json_keys(results)) AS country
    FROM {{ source('tmdb', 'watch_providers') }}
),

-- 2. One row per availability type. The type is also a JSON key, e.g. 'flatrate'
types AS (
    SELECT
        snapshot_date,
        media_type,
        title_id,
        country,
        results -> country AS country_data,
        unnest(json_keys(results -> country)) AS availability_type
    FROM countries
),

-- 3. One row per provider
providers AS (
    SELECT
        snapshot_date,
        media_type,
        title_id,
        country,
        availability_type,
        unnest(CAST(country_data -> availability_type AS JSON[])) AS provider
    FROM types
    -- 'link' is a URL to the TMDB page, not an availability type
    WHERE availability_type != 'link'
)

-- 4. One column per field, with the right type
SELECT
    snapshot_date,
    media_type,
    title_id,
    media_type || '-' || title_id AS title_key,
    country,
    availability_type,
    CAST(provider ->> 'provider_id' AS BIGINT) AS provider_id,
    provider ->> 'provider_name' AS provider_name
FROM providers

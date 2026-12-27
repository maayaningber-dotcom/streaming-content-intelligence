-- Grain: one row per snapshot_date x media_type x time_window x title

-- 1. One row per page. The list name exists only in the file name, e.g. 'tv_week'
WITH pages AS (
    SELECT
        dt AS snapshot_date,
        parse_filename(filename, true, 'both_slash') AS list_name,
        page,
        results
    FROM {{ source('tmdb', 'trending') }}
),

-- 2. One row per title
titles AS (
    SELECT
        snapshot_date,
        split_part(list_name, '_', 1) AS media_type,
        split_part(list_name, '_', 2) AS time_window,
        page,
        unnest(results) AS title,
        generate_subscripts(results, 1) AS position_in_page
    FROM pages
),

-- 3. One column per field, with the right type
fields AS (
    SELECT
        snapshot_date,
        media_type,
        time_window,
        CAST(title ->> 'id' AS BIGINT) AS title_id,
        media_type || '-' || (title ->> 'id') AS title_key,
        -- Movies use 'title', TV uses 'name'
        coalesce(title ->> 'title', title ->> 'name') AS title_name,
        -- 20 titles per page
        (page - 1) * 20 + position_in_page AS trending_rank,
        CAST(title ->> 'popularity' AS DOUBLE) AS popularity
    FROM titles
)

-- 4. A title can appear on two pages when the order shifts between requests: keep the first
SELECT *
FROM fields
QUALIFY row_number() OVER (
    PARTITION BY snapshot_date, media_type, time_window, title_id
    ORDER BY trending_rank
) = 1

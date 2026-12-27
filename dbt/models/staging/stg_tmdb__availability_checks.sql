-- Grain: one row per snapshot_date x title that was checked for availability
-- Tells "checked and not available" apart from "not checked that day".
-- Without it, a day a title was not checked would look like it left every platform.

select
    dt as snapshot_date,
    media_type,
    id as title_id,
    media_type || '-' || id as title_key,
    json_exists(results, '$.IL') as has_il_data,
    json_exists(results, '$.US') as has_us_data
from {{ source('tmdb', 'watch_providers') }}

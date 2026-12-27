-- Grain: one row per title x fetched_date (each title is refreshed about once a week)
-- The current version of a title is its latest fetched_date.
-- popularity and votes are left out on purpose: they change daily and are already in
-- stg_tmdb__trending. Here they would make every refresh look like a changed title.

with details as (

    select
        dt as fetched_date,
        json as title
    from {{ source('tmdb', 'title_details') }}

)

select
    fetched_date,
    title ->> 'media_type' as media_type,
    cast(title ->> 'id' as bigint) as title_id,
    (title ->> 'media_type') || '-' || (title ->> 'id') as title_key,

    -- movies use title / release_date, TV uses name / first_air_date
    coalesce(title ->> 'title', title ->> 'name') as title_name,
    coalesce(title ->> 'original_title', title ->> 'original_name') as original_title_name,
    cast(
        nullif(coalesce(title ->> 'release_date', title ->> 'first_air_date'), '') as date
    ) as release_date,
    title ->> 'original_language' as original_language,
    cast(title -> 'origin_country' as varchar[]) as origin_countries,
    title ->> 'status' as status,

    -- movies only. TMDB returns 0 when the value is unknown
    nullif(cast(title ->> 'runtime' as integer), 0) as runtime_minutes,
    nullif(cast(title ->> 'budget' as bigint), 0) as budget_usd,
    nullif(cast(title ->> 'revenue' as bigint), 0) as revenue_usd,

    -- TV only
    title ->> 'type' as tv_type,
    cast(title ->> 'in_production' as boolean) as is_in_production,
    cast(title ->> 'number_of_seasons' as integer) as number_of_seasons,
    cast(title ->> 'number_of_episodes' as integer) as number_of_episodes,
    cast(nullif(title ->> 'last_air_date', '') as date) as last_air_date
from details

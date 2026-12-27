-- Grain: one row per snapshot_date x media_type x time_window x title

with pages as (

    select
        dt as snapshot_date,
        parse_filename(filename, true, 'both_slash') as list_name,  -- e.g. 'tv_week'
        page,
        results
    from {{ source('tmdb', 'trending') }}

),

titles as (

    select
        snapshot_date,
        split_part(list_name, '_', 1) as media_type,
        split_part(list_name, '_', 2) as time_window,
        page,
        unnest(results) as title,
        generate_subscripts(results, 1) as position_in_page
    from pages

),

renamed as (

    select
        snapshot_date,
        media_type,
        time_window,
        cast(title ->> 'id' as bigint) as title_id,
        media_type || '-' || (title ->> 'id') as title_key,

        -- 20 results per page. Approximate: the order shifts between page requests
        (page - 1) * 20 + position_in_page as trending_rank,

        -- movies use title / release_date, TV uses name / first_air_date
        coalesce(title ->> 'title', title ->> 'name') as title_name,
        cast(
            nullif(coalesce(title ->> 'release_date', title ->> 'first_air_date'), '') as date
        ) as release_date,
        title ->> 'original_language' as original_language,

        cast(title ->> 'popularity' as double) as popularity,
        cast(title ->> 'vote_average' as double) as vote_average,
        cast(title ->> 'vote_count' as integer) as vote_count
    from titles

)

select *
from renamed
-- The same title can appear on two pages when the order shifts mid-fetch: keep the first
qualify row_number() over (
    partition by snapshot_date, media_type, time_window, title_id
    order by trending_rank
) = 1

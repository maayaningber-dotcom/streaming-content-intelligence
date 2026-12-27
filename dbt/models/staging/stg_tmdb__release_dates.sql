-- Grain: one row per movie x fetched_date x country x release_type x release_date x note
-- Movies only: TMDB has no release dates by country for TV

with countries as (

    select
        dt as fetched_date,
        cast(json ->> 'id' as bigint) as title_id,
        unnest(cast(json -> 'release_dates' -> 'results' as json[])) as country
    from {{ source('tmdb', 'title_details') }}
    where json ->> 'media_type' = 'movie'

),

releases as (

    select
        fetched_date,
        title_id,
        country ->> 'iso_3166_1' as country_code,
        unnest(cast(country -> 'release_dates' as json[])) as release
    from countries

)

select distinct
    fetched_date,
    title_id,
    'movie-' || title_id as title_key,
    country_code,
    case cast(release ->> 'type' as integer)
        when 1 then 'premiere'
        when 2 then 'theatrical_limited'
        when 3 then 'theatrical'
        when 4 then 'digital'
        when 5 then 'physical'
        when 6 then 'tv'
    end as release_type,
    cast(left(release ->> 'release_date', 10) as date) as release_date,
    coalesce(trim(release ->> 'note'), '') as note  -- sometimes names the platform or festival
from releases

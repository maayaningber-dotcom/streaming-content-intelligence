-- Grain: one row per title x fetched_date x genre

with genres as (

    select
        dt as fetched_date,
        json ->> 'media_type' as media_type,
        cast(json ->> 'id' as bigint) as title_id,
        unnest(cast(json -> 'genres' as json[])) as genre
    from {{ source('tmdb', 'title_details') }}

)

select
    fetched_date,
    media_type,
    title_id,
    media_type || '-' || title_id as title_key,
    cast(genre ->> 'id' as integer) as genre_id,
    genre ->> 'name' as genre_name
from genres

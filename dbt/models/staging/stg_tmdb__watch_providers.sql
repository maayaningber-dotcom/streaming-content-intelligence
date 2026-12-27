-- Grain: one row per snapshot_date x title x country x availability_type x provider
-- Titles with no availability have no rows here: see stg_tmdb__availability_checks

with countries as (

    select
        source.dt as snapshot_date,
        source.media_type,
        source.id as title_id,
        country.key as country_code,
        country.value as offers
    from {{ source('tmdb', 'watch_providers') }} as source,
        json_each(source.results) as country

),

availability_types as (

    -- Reads whatever types exist instead of a fixed list, so a new type is not lost
    -- silently: it reaches the accepted_values test and fails there
    select
        countries.* exclude (offers),
        offer.key as availability_type,
        unnest(cast(offer.value as json[])) as provider
    from countries,
        json_each(countries.offers) as offer
    where offer.key != 'link'  -- a URL, not an availability type

)

select
    snapshot_date,
    media_type,
    title_id,
    media_type || '-' || title_id as title_key,
    country_code,
    availability_type,
    cast(provider ->> 'provider_id' as integer) as provider_id,
    trim(provider ->> 'provider_name') as provider_name,
    cast(provider ->> 'display_priority' as integer) as display_priority
from availability_types

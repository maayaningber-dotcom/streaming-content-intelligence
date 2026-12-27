-- Fails if two rows have the same values in all the given columns
{% test unique_combination(model, columns) %}

SELECT
    {{ columns | join(', ') }},
    count(*) AS row_count
FROM {{ model }}
GROUP BY {{ columns | join(', ') }}
HAVING count(*) > 1

{% endtest %}

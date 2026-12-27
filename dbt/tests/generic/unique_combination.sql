{#
  Checks the grain of a model: no two rows share the same values in `columns`.
  The built-in `unique` test covers one column only.
#}
{% test unique_combination(model, columns) %}

select
    {{ columns | join(', ') }},
    count(*) as row_count
from {{ model }}
group by {{ columns | join(', ') }}
having count(*) > 1

{% endtest %}

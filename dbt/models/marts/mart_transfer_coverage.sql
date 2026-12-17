-- H3: Are transfers to county stores keeping up with county-store sales?
-- Grain: item x year, over the same summer months each year (default Jun-Aug) so years compare fairly.
-- Both measures are CASES. Totals over the window (not single months) because the warehouse can ship
-- in one month for sales in the next; a one-month gap alone is not a shortfall.
{% set months = var('coverage_months', [6, 7, 8]) %}
{% set item_type = var('coverage_item_type', 'WINE') %}
{% set low = var('coverage_low', 0.9) %}
{% set high = var('coverage_high', 1.1) %}

with item_month as (
    select
        extract(year from f.month_start)::int  as year,
        f.month_start,
        f.item_key,
        sum(f.retail_sales_cases)              as sales_cases,
        sum(f.retail_transfers_cases)          as transfer_cases
    from {{ ref('fct_sales_monthly') }} f
    join {{ ref('dim_item') }} i using (item_key)
    where i.item_type = '{{ item_type }}'
      and extract(month from f.month_start) in ({{ months | join(', ') }})
    group by 1, 2, 3
),

item_year as (
    select
        year,
        item_key,
        count(*)                                                        as months_present,
        count(*) filter (where sales_cases > 0)                         as months_with_sales,
        count(*) filter (where sales_cases > 0 and transfer_cases < sales_cases) as months_short,
        sum(sales_cases)                                                as sales_cases,
        sum(transfer_cases)                                             as transfer_cases
    from item_month
    group by 1, 2
)

select
    year,
    item_key,
    months_present,
    months_with_sales,
    months_short,
    sales_cases,
    transfer_cases,
    transfer_cases - sales_cases                                         as net_gap_cases,
    case when sales_cases > 0 then transfer_cases / sales_cases end      as coverage_ratio,
    case
        when sales_cases <= 0 or sales_cases is null                      then 'no store sales'
        when transfer_cases / sales_cases < {{ low }} and months_short >= 2 then 'under-supplied'
        when transfer_cases / sales_cases > {{ high }}                    then 'over-supplied'
        else 'balanced'
    end                                                                  as supply_status
from item_year

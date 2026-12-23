-- H5: Did store wine sales fall because of a smaller range, or because the same wines sell less?
-- Grain: item x channel x year. Units: cases. Jun-Aug 2019 vs Jun-Aug 2026.
-- item_group is based on STORE sales; licensee sales of the same wines are kept for comparison.
with item_year as (
    select f.item_key,
           extract(year from f.month_start)::int as year,
           sum(f.retail_sales_cases)    as store_cases,
           sum(f.warehouse_sales_cases) as licensee_cases
    from {{ ref('fct_sales_monthly') }} f
    join {{ ref('dim_item') }} i using (item_key)
    where i.item_type = 'WINE'
      and extract(month from f.month_start) in (6, 7, 8)
      and extract(year from f.month_start) in (2019, 2026)
    group by 1, 2
),

flags as (
    select item_key,
           coalesce(max(store_cases) filter (where year = 2019), 0) > 0 as sold_2019,
           coalesce(max(store_cases) filter (where year = 2026), 0) > 0 as sold_2026
    from item_year
    group by 1
)

select y.item_key,
       ch.channel,
       y.year,
       case
           when f.sold_2019 and f.sold_2026 then 'Sold both summers'
           when f.sold_2019 then 'Only sold in 2019'
           else 'Only sold in 2026'
       end as item_group,
       coalesce(ch.cases, 0) as cases
from item_year y
join flags f using (item_key)
cross join lateral (values
    ('Stores', y.store_cases),
    ('Licensees', y.licensee_cases)
) as ch(channel, cases)
where f.sold_2019 or f.sold_2026

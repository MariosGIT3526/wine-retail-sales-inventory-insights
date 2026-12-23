-- H4: Is wine supply to county stores concentrated in a few suppliers, and why did shares move?
-- Grain: year x supplier x origin. Units: cases. Same summer months (Jun-Aug) each year.
-- origin compares each 2026 item's supplier with its last supplier before 2021.
with sales as (
    select extract(year from f.month_start)::int as year,
           f.item_key,
           f.supplier_key,
           sum(f.retail_sales_cases) as cases
    from {{ ref('fct_sales_monthly') }} f
    join {{ ref('dim_item') }} i using (item_key)
    where i.item_type = 'WINE'
      and extract(month from f.month_start) in (6, 7, 8)
      and extract(year from f.month_start) in (2017, 2019, 2026)
    group by 1, 2, 3
    having sum(f.retail_sales_cases) > 0
),

before_2021 as (
    select distinct on (f.item_key)
           f.item_key,
           s.supplier_name as old_supplier
    from {{ ref('fct_sales_monthly') }} f
    join {{ ref('dim_supplier') }} s using (supplier_key)
    where f.month_start < '2021-01-01'
    order by f.item_key, f.month_start desc
)

select n.year,
       n.supplier_key,
       s.supplier_name,
       case
           when n.year < 2021 then 'Own wines'
           when b.old_supplier is null then 'New since 2020'
           when b.old_supplier = s.supplier_name then 'Own wines'
           when b.old_supplier like 'CONSTELLATION%' then 'Formerly Constellation'
           else 'From another supplier'
       end as origin,
       count(*) as items,
       sum(n.cases) as cases
from sales n
join {{ ref('dim_supplier') }} s using (supplier_key)
left join before_2021 b using (item_key)
group by 1, 2, 3, 4

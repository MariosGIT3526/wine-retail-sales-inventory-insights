-- H6: Do wine purchase orders follow demand?
-- Grain: item. Units: average cases per month.
-- Demand = stores + licensees, because ABS buys for both. Fixed window: orders Sep-Nov 2026.
with bought as (
    select item_key, sum(purchased_cases) / 3 as bought
    from {{ ref('fct_purchases_monthly') }}
    where month_start between '2026-09-01' and '2026-11-01'
    group by 1
),

sold as (
    select item_key,
           coalesce(sum(coalesce(retail_sales_cases, 0) + coalesce(warehouse_sales_cases, 0))
             filter (where month_start between '2026-06-01' and '2026-08-01'), 0) / 3 as sold_summer,
           coalesce(sum(coalesce(retail_sales_cases, 0) + coalesce(warehouse_sales_cases, 0))
             filter (where month_start = '2026-11-01'), 0) as sold_november
    from {{ ref('fct_sales_monthly') }}
    where month_start between '2026-06-01' and '2026-11-01'
    group by 1
),

joined as (
    select i.item_key,
           i.item_name,
           greatest(coalesce(s.sold_summer, 0), 0)   as sold_summer,
           greatest(coalesce(s.sold_november, 0), 0) as sold_november,
           greatest(coalesce(b.bought, 0), 0)        as bought
    from {{ ref('dim_item') }} i
    left join sold s using (item_key)
    left join bought b using (item_key)
    where i.item_type = 'WINE'
)

select item_key,
       item_name,
       sold_summer,
       sold_november,
       bought,
       case
           when sold_summer < 10 then 'Small seller'
           when bought < 0.7 * least(sold_summer, sold_november) then 'Bought well under sales'
           when bought > 1.5 * greatest(sold_summer, sold_november) then 'Bought well over sales'
           else 'In line'
       end as order_status
from joined
where sold_summer > 0 or bought > 0

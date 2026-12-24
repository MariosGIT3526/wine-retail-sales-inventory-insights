-- H2: Is warehouse wine stock out of line with sales?
-- Grain: item, latest inventory snapshot. Inventory is counted in BOTTLES, held in whole cases
-- (data-quality log #7), so it is converted to cases before comparing with sales.
-- cases_out = cases leaving the warehouse per month (stores + licensees), latest two months with data.
with pack as (
    select f.item_key,
           case i.size
               when '750ML' then case when bool_and(f.on_hand_qty::int % 12 = 0) then 12 else 6 end
               when '1.5L'  then 6
               when '3L'    then case when bool_and(f.on_hand_qty::int % 6 = 0) then 6 else 4 end
               when '5L'    then 4
               when '500ML' then 12
               when '187ML' then 24
           end as bottles_per_case
    from {{ ref('fct_inventory_daily') }} f
    join {{ ref('dim_item') }} i using (item_key)
    where i.item_type = 'WINE'
      and f.on_hand_qty > 0
    group by f.item_key, i.size
),

stock as (
    select f.item_key,
           f.snapshot_date,
           p.bottles_per_case,
           f.on_hand_qty / p.bottles_per_case as cases_on_hand,
           f.on_hand_qty * f.price            as retail_value
    from {{ ref('fct_inventory_daily') }} f
    join pack p using (item_key)
    where f.snapshot_date = (select max(snapshot_date) from {{ ref('fct_inventory_daily') }})
      and f.on_hand_qty > 0
      and p.bottles_per_case is not null
),

recent_months as (
    select distinct month_start
    from {{ ref('fct_sales_monthly') }}
    order by month_start desc
    limit 2
),

outflow as (
    select item_key,
           greatest(sum(coalesce(retail_transfers_cases, 0) + coalesce(warehouse_sales_cases, 0)) / 2, 0) as cases_out
    from {{ ref('fct_sales_monthly') }}
    where month_start in (select month_start from recent_months)
    group by 1
),

supply as (
    select s.*,
           coalesce(o.cases_out, 0)                 as cases_out,
           s.cases_on_hand / nullif(o.cases_out, 0) as months_of_supply
    from stock s
    left join outflow o using (item_key)
)

select v.item_key,
       i.item_name,
       v.snapshot_date,
       v.bottles_per_case,
       v.cases_on_hand,
       v.cases_out,
       v.months_of_supply,
       v.retail_value,
       case when v.months_of_supply is null then 'Not moving'
            when v.months_of_supply < 0.5 then 'Under 2 weeks'
            when v.months_of_supply <= 2 then '2 weeks to 2 months'
            when v.months_of_supply <= 3 then '2 to 3 months'
            else 'Over 3 months' end as supply_band,
       case when v.months_of_supply is null then 5
            when v.months_of_supply < 0.5 then 1
            when v.months_of_supply <= 2 then 2
            when v.months_of_supply <= 3 then 3
            else 4 end as band_order,
       coalesce(m.order_status, 'No recent orders or sales') as order_status
from supply v
join {{ ref('dim_item') }} i using (item_key)
left join {{ ref('mart_purchase_match') }} m using (item_key)

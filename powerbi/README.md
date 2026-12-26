# Power BI layer

`MarylandDashboard.pbix` is the finished report. Open it in Power BI Desktop, or see the
[PDF version](../docs/MarylandWineDashboard.pdf).

- **Source:** the report imports the dbt `marts` tables from Postgres (Supabase), plus the `rls_category_access` seed.
  Opening the file shows the saved data. Refreshing it needs your own database login.
- **Relationships:** facts and marts link to `dim_item`, `dim_supplier` and `dim_date`, many-to-one and single direction.
  Keep the direction single: a two-way link lets the security role hide other categories too.
- **Row-level security:** one dynamic role, `Category Manager`, matches the signed-in email to `rls_category_access`.
  Tables that only hold wine are hidden from anyone without wine access. Test it with **Modeling → View as**.
  Access is by item type because the source data has no store column (data-quality log #11).

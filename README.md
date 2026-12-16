# dbt + Snowflake: Jaffle Shop Analytics
 
A hands-on **dbt (data build tool)** project on **Snowflake**, built with dbt's classic *Jaffle Shop* sample data: customers, orders and Stripe payments. Raw data is loaded into Snowflake with `COPY INTO`, then transformed with dbt into clean, tested and documented models across a layered architecture.
 
---
 
## Architecture
 
```mermaid
flowchart LR
    S3[(Public S3<br/>dbt-tutorial-public)] -->|COPY INTO| RAW[raw schema<br/>customers · orders · payment]
    RAW -->|source| STG[staging<br/>stg_* models]
    STG -->|ref| CLEAN[clean]
    CLEAN -->|ref| CONS[consumption<br/>dim_customers ...]
    TESTS[[dbt tests]] -.-> STG
    TESTS -.-> CONS
    FRESH[[source freshness]] -.-> RAW
```
 
| Schema | Purpose | Built by |
|---|---|---|
| `raw` | Source data loaded as-is, with load timestamps | Snowflake SQL (`01.common.sql`) |
| `staging` | One model per source table: renaming, light casting | dbt |
| `clean` | Cleaned and standardised intermediate models | dbt |
| `consumption` | Business-ready dimensions and facts | dbt |
 
**Modern data stack split:** Snowflake stores and computes, and dbt defines the transformations (the "T" in ELT) as version-controlled SQL with built-in testing and documentation.
 
---
 
## 1. Raw Layer Setup (`01.common.sql`)
 
This script creates the database, the four schemas and three raw tables, then loads them straight from dbt's **public S3 bucket**. The bucket is public, so no credentials or storage integration are needed.
 
| Raw table | Source file | Audit column |
|---|---|---|
| `raw.customers` | `jaffle_shop_customers.csv` | — |
| `raw.orders` | `jaffle_shop_orders.csv` | `_etl_loaded_at` |
| `raw.payment` | `stripe_payments.csv` | `_batched_at` |
 
```sql
COPY INTO dbt_jaffle.raw.orders (id, user_id, order_date, status)
FROM 's3://dbt-tutorial-public/jaffle_shop_orders.csv'
FILE_FORMAT = (TYPE = 'CSV' FIELD_DELIMITER = ',' SKIP_HEADER = 1);
```
 
The `_etl_loaded_at` and `_batched_at` columns default to `CURRENT_TIMESTAMP`. They record when each row was loaded and drive dbt's **source freshness** checks.
 
---
 
## 2. dbt Sources
 
Raw tables are declared as **sources** in YAML, so models never hard-code database or schema names:
 
```yaml
sources:
  - name: jaffle_shop
    database: dbt_jaffle
    schema: raw
    tables:
      - name: customers
      - name: orders
        config:
          loaded_at_field: _etl_loaded_at
        freshness:
          warn_after:  {count: 12, period: hour}
          error_after: {count: 24, period: hour}
```
 
```sql
select * from {{ source('jaffle_shop', 'customers') }}
-- compiles to: dbt_jaffle.raw.customers
```
 
- `source()` refers to tables that exist **outside** dbt; `ref()` refers to models **built by** dbt. `ref()` is also how dbt works out the dependency graph and build order.
- Because database and schema are defined once in YAML, switching from DEV to PROD only means changing the YAML.
 
---
 
## 3. Models
 
Models follow the **CTE pattern**: import CTEs, then logical CTEs, then a final `select`.
 
```sql
-- dim_customers: one row per customer, with order history
with customers as (
    select id as customer_id, first_name, last_name
    from {{ ref('stg_customers') }}
),
orders as (
    select
        user_id         as customer_id,
        min(order_date) as first_order_date,
        max(order_date) as most_recent_order_date,
        count(id)       as number_of_orders
    from {{ ref('stg_orders') }}
    group by user_id
),
final as (
    select
        c.customer_id,
        c.first_name,
        c.last_name,
        o.first_order_date,
        o.most_recent_order_date,
        coalesce(o.number_of_orders, 0) as number_of_orders
    from customers c
    left join orders o on c.customer_id = o.customer_id
)
select * from final
```
 
> **Lesson learned:** `order` is a reserved word in SQL and can't be used as a CTE name. Use `orders` instead.
 
---
 
## 4. Data Quality Tests
 
Snowflake enforces only `NOT NULL`. `PRIMARY KEY`, `UNIQUE` and `FOREIGN KEY` constraints are metadata only. **dbt tests** close that gap by running real SQL checks after each build:
 
```yaml
models:
  - name: stg_customers
    columns:
      - name: customer_id
        tests: [unique, not_null]
 
  - name: stg_orders
    columns:
      - name: status
        tests:
          - accepted_values:
              values: ['placed', 'shipped', 'completed', 'return_pending', 'returned']
      - name: customer_id
        tests:
          - relationships:
              to: ref('stg_customers')
              field: customer_id
```
 
| Test | Checks |
|---|---|
| `unique` / `not_null` | Primary-key integrity |
| `accepted_values` | Column values come from an allowed list |
| `relationships` | Referential integrity between models |
 
---
 
## 5. Source Freshness
 
```bash
dbt source freshness
```
This compares `MAX(_etl_loaded_at)` with the current time, and warns or errors if the raw data is older than the configured thresholds. It catches upstream ingestion failures before stale data reaches reports.
 
---
 
## 6. Seeds and Documentation
- **Seeds** (`dbt seed`): small, static reference CSVs (for example status or code mappings) kept in Git and loaded as tables. That gives them version control, the same data in every environment, and a self-contained project.
- **Docs** (`dbt docs generate` and `dbt docs serve`): a documentation site with model and column descriptions plus the **lineage graph**. It is a snapshot, so it is regenerated on each deploy, for example as a step in a dbt Cloud job or in CI/CD.
 
---
 
## How to Run
 
```bash
# 1. In Snowflake: create the database and schemas and load the raw data
#    (run 01.common.sql with the SYSADMIN role and the COMPUTE_WH warehouse)
 
# 2. In dbt (Cloud or Core):
dbt deps                 # install packages (if any)
dbt seed                 # load reference CSVs
dbt run                  # build all models
dbt test                 # run data quality tests
dbt source freshness     # check that the raw data is fresh
dbt docs generate        # build the documentation and lineage
```
 
---
 
## Notes
- `payment.amount` is stored in **cents** in the source data. Divide it by 100 in the staging model to get dollars.
- `dbt run` builds tables and views in Snowflake. To look at the results, query the target schema in Snowflake.
 
---
 
## Future Enhancements
- **Payments modelling**: a `stg_payments` model (amount converted to dollars) and an `fct_orders` fact table with the order amount per payment method.
- **Customer lifetime value** in `dim_customers`.
- **Custom schema routing** with a `generate_schema_name` macro, so models land in `staging`, `clean` and `consumption` without dbt's default schema-prefix concatenation.
- **Unit tests** (dbt 1.8+) to validate transformation logic with mock inputs.
- **CI/CD**: run `dbt build` on every pull request and publish the docs automatically.
 
---
 
## Tech Stack
**dbt** (sources, models, tests, freshness, seeds, docs) · **Snowflake** · **SQL / Jinja** · **YAML** · Public S3 sample data
 

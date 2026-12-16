use role sysadmin;
use warehouse compute_wh;


create database if not exists dbt_jaffle;
create schema if not exists dbt_jaffle.raw;
create schema if not exists dbt_jaffle.clean;
create schema if not exists dbt_jaffle.consumption;
create schema if not exists dbt_jaffle.staging;


use schema dbt_jaffle.raw;




create or replace table dbt_jaffle.raw.customers 
( id integer,
  first_name varchar,
  last_name varchar
);

copy into dbt_jaffle.raw.customers (id, first_name, last_name)
from 's3://dbt-tutorial-public/jaffle_shop_customers.csv'
file_format = (
    type = 'CSV'
    field_delimiter = ','
    skip_header = 1
    ); 


create or replace table dbt_jaffle.raw.orders
( id integer,
  user_id integer,
  order_date date,
  status varchar,
  _etl_loaded_at timestamp default current_timestamp
);

copy into dbt_jaffle.raw.orders (id, user_id, order_date, status)
from 's3://dbt-tutorial-public/jaffle_shop_orders.csv'
file_format = (
    type = 'CSV'
    field_delimiter = ','
    skip_header = 1
    );

create or replace table dbt_jaffle.raw.payment 
( id integer,
  orderid integer,
  paymentmethod varchar,
  status varchar,
  amount integer,
  created date,
  _batched_at timestamp default current_timestamp
);

copy into dbt_jaffle.raw.payment (id, orderid, paymentmethod, status, amount, created)
from 's3://dbt-tutorial-public/stripe_payments.csv'
file_format = (
    type = 'CSV'
    field_delimiter = ','
    skip_header = 1
    );

select * from dbt_jaffle.raw.customers;
select * from dbt_jaffle.raw.orders;
select * from dbt_jaffle.raw.payment;   
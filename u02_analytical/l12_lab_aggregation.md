---
title: "Lab: Grouping and Aggregation: One Row for Each Group"
unit: "II"
lesson: 12
type: lab
tags: [GROUP BY, HAVING, COUNT, SUM, AVG, aggregate, "NULL", grain, pandas, groupby, SQL, shop, duckdb]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Grouping and Aggregation: One Row for Each Group

**Goal:** on the shop, group orders by year, region and department, see what each aggregate counts, find the `NULL`
group and keep groups with `HAVING`, say what an average is over, average orders rather than lines, ask the same
question in pandas, and answer two questions about the shop's regions and towns. This lab goes with the concept page
[Grouping and Aggregation: One Row for Each Group](l12_concept_aggregation.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 groups the shop's orders, Step 2 meets the `NULL` group and `HAVING`, Step 3 compares two averages of the same sum, Step 4 averages orders rather than lines, Step 5 asks the same question in pandas, and the two exercises of *Your Turn* compare the regions' spending and rank the towns by their average order. In class: the Setup and Steps 1 and 2; afterwards: Steps 3, 4 and 5 and the two exercises of *Your Turn*. Each Step runs a given cell; then you predict, in a text cell, what your own query will print, and run it. A cell that creates a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u02_analytical/l12_lab_aggregation.ipynb)

## Setup

As in Lessons 9 to 11, SQL runs from Python: `con.sql("...")` returns a result the program keeps using. The data is
the shop of Lesson 6, six of its tables, read into a DuckDB database in memory. DuckDB guesses each column's type
from the file, and no key is declared: each key holds in the files. There is nothing to install: DuckDB is on Colab.

```python
from pathlib import Path

import duckdb
import requests

FOLDER = Path("../u01_relational/data/shop")        # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/shop"     # on Colab: the course's site
con = duckdb.connect()                              # a database in memory
for name in ["towns", "customers", "categories", "products", "orders", "order_items"]:
    path = FOLDER / f"{name}.csv"
    if not path.exists():
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path = Path(f"/tmp/{name}.csv")
        path.write_bytes(reply.content)
    con.read_csv(str(path)).create(name)            # a table, its types guessed
    n = con.sql(f"SELECT count(*) FROM {name}").fetchone()[0]
    print(f"{name:12} {n:6,} rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
towns            30 rows
customers     3,000 rows
categories       12 rows
products        120 rows
orders       25,500 rows
order_items  55,846 rows
~~~
</details>

The six tables, as schema lines, as Lesson 6 printed them:

~~~text
towns(town PK, region FK -> regions)
categories(category PK, department FK -> departments)
customers(customer_id PK, name, town FK -> towns, joined_on)
products(product_id PK, name, category FK -> categories, price, added_on)
orders(order_id PK, customer_id FK -> customers, ordered_on)
order_items(order_id PK FK -> orders, line PK,
  product_id FK -> products, quantity, price_paid)
~~~

A guest's order has `NULL` in `customer_id`: no customer stands behind it. **Revenue** is the sum of `quantity` times
`price_paid`, the price on the order's day.
<!-- #endregion -->

## Step 1: Groups on the shop

`GROUP BY` makes one row for each group. Here the groups are the years of `ordered_on`, and each row carries three
counts that answer three questions: how many orders, how many of them have a customer, and how many different
customers placed them.

```python
by_year = con.sql("""
    SELECT year(ordered_on) AS year,
           count(*) AS orders,
           count(customer_id) AS with_customer,
           count(DISTINCT customer_id) AS customers
    FROM orders
    GROUP BY year(ordered_on)
    ORDER BY year""").fetchall()
print("year  orders  with_customer  customers")
for year, orders, with_customer, customers in by_year:
    print(f"{year} {orders:7,} {with_customer:14,} {customers:10,}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
year  orders  with_customer  customers
2023   7,000          6,560      1,013
2024   8,500          7,972      1,667
2025  10,000          9,394      2,272
~~~
</details>

Three years, three rows. `count(*)` counts a year's orders; `count(customer_id)` only those whose `customer_id` is
not `NULL`, so the difference is the guests' orders: 440 in 2023, 528 in 2024 and 606 in 2025. `count(DISTINCT
customer_id)` counts each customer once: in 2023 the 6,560 orders with a customer came from 1,013 customers.
<!-- #endregion -->

### Your part: regions, and departments by year

**(a)** The orders by region: `orders LEFT JOIN customers`, then `LEFT JOIN towns`, grouped by `towns.region`. In a
text cell, before you run it: how many rows will it print, and what will the `None` row be? (Python prints `NULL` as
`None`.)

```python
# for region, orders in con.sql("""
#     SELECT towns.region AS region, count(*) AS orders
#     FROM orders
#     LEFT JOIN customers ON ____
#     LEFT JOIN towns ON ____
#     GROUP BY ____
#     ORDER BY region""").fetchall():
#     print(f"{region}: {orders:,}")
```

**(b)** The revenue by department and year: `order_items` joined to `orders`, `products` and `categories`, grouped by
`categories.department` and `year(orders.ordered_on)`, the revenue as `round(sum(...), 2)`. How many groups, and which
department leads each year?

```python
# for department, year, revenue in con.sql("""
#     SELECT categories.department AS department,
#            year(orders.ordered_on) AS year,
#            round(sum(____), 2) AS revenue
#     FROM order_items
#     JOIN orders ON order_items.order_id = orders.order_id
#     JOIN products ON order_items.product_id = products.product_id
#     JOIN categories ON products.category = categories.category
#     GROUP BY ____
#     ORDER BY department, year""").fetchall():
#     print(f"{department:7} {year} {revenue:12,.2f}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for region, orders in con.sql("""
    SELECT towns.region AS region, count(*) AS orders
    FROM orders
    LEFT JOIN customers ON orders.customer_id = customers.customer_id
    LEFT JOIN towns ON customers.town = towns.town
    GROUP BY towns.region
    ORDER BY region""").fetchall():
    print(f"{region}: {orders:,}")
~~~

~~~text
Central: 3,742
East: 4,419
Metro: 7,431
North: 2,881
South: 3,118
West: 2,335
None: 1,574
~~~

~~~python
for department, year, revenue in con.sql("""
    SELECT categories.department AS department,
           year(orders.ordered_on) AS year,
           round(sum(order_items.quantity * order_items.price_paid), 2) AS revenue
    FROM order_items
    JOIN orders ON order_items.order_id = orders.order_id
    JOIN products ON order_items.product_id = products.product_id
    JOIN categories ON products.category = categories.category
    GROUP BY categories.department, year(orders.ordered_on)
    ORDER BY department, year""").fetchall():
    print(f"{department:7} {year} {revenue:12,.2f}")
~~~

~~~text
Art     2023   140,064.61
Art     2024   165,234.28
Art     2025   202,551.54
Office  2023   115,331.24
Office  2024   135,788.16
Office  2025   165,327.26
School  2023   101,891.03
School  2024   126,732.91
School  2025   151,409.57
Tech    2023   129,655.98
Tech    2024   154,072.40
Tech    2025   195,904.42
~~~
</details>

**(a)** Seven rows: the six regions and the `NULL` group. The `None` row holds the 1,574 guests' orders: no customer,
so no town and no region. It is not a region. **(b)** Twelve groups: four departments times three years, and every
pair occurs. Art leads each year: 2023, 2024 and 2025.
<!-- #endregion -->

## Step 2: The NULL group, and HAVING

The customers with 50 orders or more, twice: once as written, once with `WHERE customer_id IS NOT NULL`. `HAVING`
keeps the groups for which its condition is true, after `GROUP BY` has made them.

```python
TOP_ALL = """
    SELECT customer_id, count(*) AS orders
    FROM orders
    GROUP BY customer_id
    HAVING count(*) >= 50
    ORDER BY orders DESC, customer_id"""
TOP_NAMED = """
    SELECT customer_id, count(*) AS orders
    FROM orders
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
    HAVING count(*) >= 50
    ORDER BY orders DESC, customer_id"""
for sql in [TOP_ALL, TOP_NAMED]:
    top = con.sql(sql).fetchall()
    print(len(top), "groups, the first three:", top[:3])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
18 groups, the first three: [(None, 1574), (159, 61), (452, 58)]
17 groups, the first three: [(159, 61), (452, 58), (927, 55)]
~~~
</details>

The first query's top group is not a customer. `GROUP BY` puts every `NULL` `customer_id` in one group, the `NULL`
group: the 1,574 guests' orders, which pass `HAVING count(*) >= 50` like any other group. `WHERE customer_id IS NOT
NULL` removes those rows before the groups are made, and 17 customers remain; customer 159 placed the most orders,
61.
<!-- #endregion -->

### Your part: where the year goes

**(a)** How many customers placed 10 orders or more in 2025, and how many in the three years, 2023 to 2025? In a text
cell first: does the year go in `WHERE` or in `HAVING`, and the 10?

```python
# top = con.sql("""
#     SELECT customer_id, count(*) AS orders
#     FROM orders
#     WHERE ____
#     GROUP BY customer_id
#     HAVING ____""").fetchall()
# print("2025:", len(top), "customers")
```

**(b)** Put the year in `HAVING` instead: `HAVING count(*) >= 10 AND ordered_on >= '2025-01-01'`. What does DuckDB
answer, and why? The cell stops with an error: that is the answer.

**(c)** The regions with fewer than 3,000 orders: Step 1's query (a) with `HAVING`. Which rows, and which of them is
no region?

```python
# for region, orders in con.sql("""
#     SELECT towns.region AS region, count(*) AS orders
#     FROM orders
#     LEFT JOIN customers ON orders.customer_id = customers.customer_id
#     LEFT JOIN towns ON customers.town = towns.town
#     GROUP BY towns.region
#     HAVING ____
#     ORDER BY region""").fetchall():
#     print(f"{region}: {orders:,}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
top = con.sql("""
    SELECT customer_id, count(*) AS orders
    FROM orders
    WHERE customer_id IS NOT NULL
      AND ordered_on >= '2025-01-01'
      AND ordered_on < '2026-01-01'
    GROUP BY customer_id
    HAVING count(*) >= 10""").fetchall()
print("2025:", len(top), "customers")
top = con.sql("""
    SELECT customer_id, count(*) AS orders
    FROM orders
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
    HAVING count(*) >= 10""").fetchall()
print("2023 to 2025:", len(top), "customers")
~~~

~~~text
2025: 218 customers
2023 to 2025: 853 customers
~~~

~~~python
top = con.sql("""
    SELECT customer_id, count(*) AS orders
    FROM orders
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
    HAVING count(*) >= 10 AND ordered_on >= '2025-01-01'""").fetchall()
~~~

~~~text
Binder Error: column ordered_on must appear in the GROUP BY clause
or be used in an aggregate function
~~~

~~~python
for region, orders in con.sql("""
    SELECT towns.region AS region, count(*) AS orders
    FROM orders
    LEFT JOIN customers ON orders.customer_id = customers.customer_id
    LEFT JOIN towns ON customers.town = towns.town
    GROUP BY towns.region
    HAVING count(*) < 3000
    ORDER BY region""").fetchall():
    print(f"{region}: {orders:,}")
~~~

~~~text
North: 2,881
West: 2,335
None: 1,574
~~~
</details>

**(a)** 218 and 853 customers, in 2025 and in the three years. The year chooses rows, so it goes in `WHERE`, before the
groups; the 10 is a condition on a group's `count(*)`, so it goes in `HAVING`. `customer_id IS NOT NULL` keeps the
guests out: without it the `NULL` group, with 606 orders in 2025, would pass as a customer. **(b)** DuckDB refuses
the query: a group of one customer holds many orders and many dates, so `ordered_on` is neither grouped nor
aggregated, and `HAVING` sees only the groups. **(c)** North with 2,881, West with 2,335, and the `NULL` group with
1,574, which is no region: the guests' orders pass `HAVING` as any group does.
<!-- #endregion -->

## Step 3: What an average is over

`spend_2025` has one row for each customer, made by a left join as in Lesson 11: `spent` is the customer's revenue
in 2025, and `NULL` for a customer with no 2025 line. It is `NULL` only then: no line of `order_items` has a `NULL`
`quantity` or `price_paid` (0 lines with each, as the second cell checks). The cell then averages `spent` twice.

```python
con.sql("""
    CREATE TABLE spend_2025 AS
    SELECT customers.customer_id,
           sum(order_items.quantity * order_items.price_paid) AS spent
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
                    AND orders.ordered_on >= '2025-01-01'
                    AND orders.ordered_on < '2026-01-01'
    LEFT JOIN order_items ON orders.order_id = order_items.order_id
    GROUP BY customers.customer_id""")
customers, buyers, total, avg_spent, avg_coalesced = con.sql("""
    SELECT count(*), count(spent), sum(spent),
           avg(spent), avg(coalesce(spent, 0))
    FROM spend_2025""").fetchone()
print(f"customers {customers:,}, with a 2025 purchase {buyers:,}")
print(f"sum(spent):              {total:10,.2f}")
print(f"avg(spent):              {avg_spent:10,.2f}")
print(f"avg(coalesce(spent, 0)): {avg_coalesced:10,.2f}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
customers 3,000, with a 2025 purchase 2,272
sum(spent):              673,790.85
avg(spent):                  296.56
avg(coalesce(spent, 0)):     224.60
~~~
</details>
<!-- #endregion -->

```python
no_quantity, no_price = con.sql("""
    SELECT count(*) - count(quantity), count(*) - count(price_paid)
    FROM order_items""").fetchone()
print(f"lines with quantity NULL: {no_quantity}, with price_paid NULL: {no_price}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
lines with quantity NULL: 0, with price_paid NULL: 0
~~~
</details>

Both averages share one sum, 673,790.85, and divide it by different rows: which rows each is over is
the question of (a) below.
<!-- #endregion -->

### Your part: two quotients

**(a)** Before you run it, in a text cell: which of the two averages above equals `sum(spent) / count(spent)`, and
which `sum(spent) / count(*)`? Then run both, with `min(spent)` and `max(spent)`. Is the minimum a 0?

```python
# q_count_spent, q_count_star, lowest, highest = con.sql("""
#     SELECT sum(spent) / ____, sum(spent) / ____,
#            ____, ____
#     FROM spend_2025""").fetchone()
# print(f"sum(spent) / count(spent): {q_count_spent:8.2f}")
# print(f"sum(spent) / count(*):     {q_count_star:8.2f}")
# print(f"min(spent): {lowest:.2f}, max(spent): {highest:.2f}")
```

**(b)** `spend_2025` starts from `customers`, so the guests' orders are not in it. Their 2025 revenue, and how many
orders it comes from:

```python
# revenue, orders = con.sql("""
#     SELECT sum(order_items.quantity * order_items.price_paid),
#            count(DISTINCT orders.order_id)
#     FROM orders
#     JOIN order_items ON orders.order_id = order_items.order_id
#     WHERE ____""").fetchone()
# print(f"guests in 2025: revenue {revenue:,.2f} over {orders:,} orders")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
q_count_spent, q_count_star, lowest, highest = con.sql("""
    SELECT sum(spent) / count(spent), sum(spent) / count(*),
           min(spent), max(spent)
    FROM spend_2025""").fetchone()
print(f"sum(spent) / count(spent): {q_count_spent:8.2f}")
print(f"sum(spent) / count(*):     {q_count_star:8.2f}")
print(f"min(spent): {lowest:.2f}, max(spent): {highest:.2f}")
~~~

~~~text
sum(spent) / count(spent):   296.56
sum(spent) / count(*):       224.60
min(spent): 1.75, max(spent): 1708.37
~~~

~~~python
revenue, orders = con.sql("""
    SELECT sum(order_items.quantity * order_items.price_paid),
           count(DISTINCT orders.order_id)
    FROM orders
    JOIN order_items ON orders.order_id = order_items.order_id
    WHERE orders.customer_id IS NULL
      AND orders.ordered_on >= '2025-01-01'
      AND orders.ordered_on < '2026-01-01'""").fetchone()
print(f"guests in 2025: revenue {revenue:,.2f} over {orders:,} orders")
~~~

~~~text
guests in 2025: revenue 41,401.94 over 606 orders
~~~
</details>

**(a)** The four numbers are 296.56, 224.60, 1.75 and 1708.37. `avg(spent)` is `sum(spent) / count(spent)`: it
skips the 728 customers whose `spent` is `NULL`, so it is over the 2,272 buyers. `avg(coalesce(spent, 0))` is
`sum(spent) / count(*)`: it makes each `NULL` a 0 first, so it is over all 3,000 customers. Neither is wrong: they
answer different questions, and the name of a result does not say which. The minimum is a buyer's: `min` skips the
`NULL`s as `avg` does, so it is not 0. **(b)** 41,401.94 over 606 orders, the guests' 2025 orders counted in Step 1.
Neither average includes them.
<!-- #endregion -->

## Step 4: Orders, not lines

The manager asks for the average order, and two numbers can answer. The first averages the lines of `order_items`.
The second makes `order_totals` first, as a table with one row for each order, its total and its number of lines, and
then averages the orders.

```python
line_avg, n_lines = con.sql("""
    SELECT avg(quantity * price_paid), count(*)
    FROM order_items""").fetchone()
con.sql("""
    CREATE TABLE order_totals AS
    SELECT order_id,
           sum(quantity * price_paid) AS total,
           count(*) AS lines
    FROM order_items
    GROUP BY order_id""")
order_avg, n_orders = con.sql("""
    SELECT avg(total), count(*)
    FROM order_totals""").fetchone()
print(f"average line:  {line_avg:6.2f} over {n_lines:6,} lines")
print(f"average order: {order_avg:6.2f} over {n_orders:6,} orders")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
average line:   31.94 over 55,846 lines
average order:  69.96 over 25,500 orders
~~~
</details>

Both run without an error, over the same revenue. The first is over the 55,846 lines: it is the average line, 31.94.
The second is over the 25,500 orders: it is the average order the manager asked for, 69.96. The same revenue gives two
averages because the rows each one is over are at two grains, lines and orders.
<!-- #endregion -->

### Your part: by year, and the check

**(a)** The average order by year: `order_totals` joined to `orders`, grouped by `year(orders.ordered_on)`, two
decimals.

```python
# for year, average in con.sql("""
#     SELECT year(orders.ordered_on) AS year,
#            round(avg(____), 2) AS average
#     FROM order_totals
#     JOIN orders ON ____
#     GROUP BY ____
#     ORDER BY year""").fetchall():
#     print(f"{year}: average order {average:.2f}")
```

**(b)** A colleague writes the same report over `order_items` joined to `orders`, with
`avg(order_items.quantity * order_items.price_paid)`. Run it: what does it average?

```python
# for year, average in con.sql("""
#     SELECT year(orders.ordered_on) AS year,
#            round(avg(____), 2) AS average
#     FROM order_items
#     JOIN orders ON ____
#     GROUP BY ____
#     ORDER BY year""").fetchall():
#     print(f"{year}: {average:.2f}")
```

**(c)** The lines per order, `n_lines / n_orders`, and the check: `line_avg` times it. Then do the same by hand with
the printed 31.94.

```python
# print(f"lines per order: {____:.2f}")
# print(f"line_avg:                     {line_avg:.4f}")
# print(f"line_avg * n_lines / n_orders: {____:.2f}")
# print(f"31.94 * n_lines / n_orders:    {____:.2f}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for year, average in con.sql("""
    SELECT year(orders.ordered_on) AS year,
           round(avg(order_totals.total), 2) AS average
    FROM order_totals
    JOIN orders ON order_totals.order_id = orders.order_id
    GROUP BY year(orders.ordered_on)
    ORDER BY year""").fetchall():
    print(f"{year}: average order {average:.2f}")
~~~

~~~text
2023: average order 69.56
2024: average order 68.45
2025: average order 71.52
~~~

~~~python
for year, average in con.sql("""
    SELECT year(orders.ordered_on) AS year,
           round(avg(order_items.quantity * order_items.price_paid), 2) AS average
    FROM order_items
    JOIN orders ON order_items.order_id = orders.order_id
    GROUP BY year(orders.ordered_on)
    ORDER BY year""").fetchall():
    print(f"{year}: {average:.2f}")
~~~

~~~text
2023: 31.56
2024: 31.47
2025: 32.61
~~~

~~~python
print(f"lines per order: {n_lines / n_orders:.2f}")
print(f"line_avg:                     {line_avg:.4f}")
print(f"line_avg * n_lines / n_orders: {line_avg * n_lines / n_orders:.2f}")
print(f"31.94 * n_lines / n_orders:    {31.94 * n_lines / n_orders:.2f}")
~~~

~~~text
lines per order: 2.19
line_avg:                     31.9443
line_avg * n_lines / n_orders: 69.96
31.94 * n_lines / n_orders:    69.95
~~~
</details>

**(a)** 69.56 in 2023, 68.45 in 2024, 71.52 in 2025. **(b)** The colleague's query is over the year's lines, not its
orders: it gives each year's average line, 31.56, 31.47 and 32.61. **(c)** An order has 2.19 lines on average, and the
average line times the lines per order is the average order. `line_avg` unrounded, Python's product and the product
by hand from the printed 31.94 are 31.9443, 69.96 and 69.95: by hand the last digit differs, since 31.94 is
`line_avg` rounded to two decimals.
<!-- #endregion -->

## Step 5: The same report in pandas

`.df()` turns a result into a pandas DataFrame (Lesson 10), and pandas asks the same question as `GROUP BY` with
`groupby`: `.size()` counts each group's rows. `regions` holds each order's `order_id` and `region`, made with Step 1
(a)'s joins.

```python
regions = con.sql("""
    SELECT orders.order_id, towns.region
    FROM orders
    LEFT JOIN customers ON orders.customer_id = customers.customer_id
    LEFT JOIN towns ON customers.town = towns.town
    ORDER BY orders.order_id""").df()
print(regions.groupby("region").size())
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
region
Central    3742
East       4419
Metro      7431
North      2881
South      3118
West       2335
dtype: int64
~~~
</details>

The six regions' counts are Step 1 (a)'s, and the `None` row of Step 1 is not printed. In `region`, a text column,
pandas keeps a missing value as `None`, and `isna()` finds it.
<!-- #endregion -->

### Your part: the missing group

**(a)** How many groups, and what is their sum? Compare with Step 1 (a): why the difference? **(b)** Add
`dropna=False` to `groupby`: groups and sum. **(c)** `spend_2025`'s `spent` as a DataFrame column, and its `.mean()`:
which of Step 3's averages is it?

```python
# sizes = regions.groupby("region").size()
# print(len(sizes), "groups, their sum", sizes.sum())
# sizes = regions.groupby(____).size()
# print(len(sizes), "groups, their sum", sizes.sum())
# spend = con.sql("SELECT spent FROM spend_2025").df()
# print(f"mean of spent: {____:.2f}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
sizes = regions.groupby("region").size()
print(len(sizes), "groups, their sum", sizes.sum())
sizes = regions.groupby("region", dropna=False).size()
print(len(sizes), "groups, their sum", sizes.sum())
spend = con.sql("SELECT spent FROM spend_2025").df()
print(f"mean of spent: {spend['spent'].mean():.2f}")
~~~

~~~text
6 groups, their sum 23926
7 groups, their sum 25500
mean of spent: 296.56
~~~
</details>

**(a)** 6 groups, which sum to 23,926 against Step 1's 25,500: `groupby` leaves out the rows whose key is missing, the
1,574 guests' orders, where `GROUP BY` made them the `NULL` group. **(b)** With `dropna=False`, 7 groups and 25,500
orders, as `GROUP BY` gave. **(c)** 296.56, `avg(spent)`: `.mean()` skips the `NaN`s, as `avg` skips the `NULL`s.
<!-- #endregion -->

## Your Turn

### Exercise 1: Spend by region

**(a)** From `spend_2025` joined to `customers` and `towns`, for each region: its customers, its buyers
(`count(spent)`), `avg(spent)` and `avg(coalesce(spent, 0))`, two decimals. **(b)** Marketing will send a coupon to
every customer of the region whose customers spent least in 2025. Which average answers that, which region does it
choose, and which region would the other average choose? **(c)** What does neither average include?

**Hint:** Step 3 says what each average is over; read the question for whom it is about.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
print("region  customers buyers avg(spent) avg(coalesce)")
for region, n_customers, n_buyers, over_buyers, over_all in con.sql("""
    SELECT towns.region AS region,
           count(*) AS customers,
           count(spend_2025.spent) AS buyers,
           round(avg(spend_2025.spent), 2) AS over_buyers,
           round(avg(coalesce(spend_2025.spent, 0)), 2) AS over_all
    FROM spend_2025
    JOIN customers ON spend_2025.customer_id = customers.customer_id
    JOIN towns ON customers.town = towns.town
    GROUP BY towns.region
    ORDER BY region""").fetchall():
    print(f"{region:7} {n_customers:9,} {n_buyers:6,} {over_buyers:10.2f} {over_all:13.2f}")
~~~

~~~text
region  customers buyers avg(spent) avg(coalesce)
Central       486    352     294.91        213.60
East          496    383     322.90        249.33
Metro         949    704     289.75        214.94
North         384    314     279.37        228.44
South         392    303     285.64        220.78
West          293    216     315.10        232.29
~~~
</details>

**(a)** Six regions; their customers add up to the 3,000 of Step 3. **(b)** The coupon goes to every customer of the
list, those who bought nothing in 2025 too, so the average must be over all of them: `avg(coalesce(spent, 0))`, which
chooses Central, 213.60. `avg(spent)` is over the buyers only and would choose North, 279.37. **(c)** The guests'
2025 revenue, 41,401.94 over 606 orders: no customer, so no region.
<!-- #endregion -->

### Exercise 2: Towns ranked by their average order

The manager wants the towns with 1,000 orders or more, ranked by their average order. A colleague writes:

~~~python
con.sql("""
    SELECT customers.town AS town,
           count(*) AS orders,
           round(avg(order_items.quantity * order_items.price_paid), 2) AS avg_order
    FROM order_items
    JOIN orders ON order_items.order_id = orders.order_id
    JOIN customers ON orders.customer_id = customers.customer_id
    GROUP BY customers.town
    HAVING count(*) >= 1000
    ORDER BY avg_order DESC, town""").fetchall()
~~~

**(a)** Run it: how many towns, and which comes first? What do its `count(*)` and its average count? **(b)** Write it
from `order_totals`: which towns, and which first? **(c)** Which orders can neither report place in a town?

**Hint:** Step 4 made `order_totals`, one row for each order.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
wrong = con.sql("""
    SELECT customers.town AS town,
           count(*) AS orders,
           round(avg(order_items.quantity * order_items.price_paid), 2) AS avg_order
    FROM order_items
    JOIN orders ON order_items.order_id = orders.order_id
    JOIN customers ON orders.customer_id = customers.customer_id
    GROUP BY customers.town
    HAVING count(*) >= 1000
    ORDER BY avg_order DESC, town""").fetchall()
print(len(wrong), "towns, the first:", wrong[0])
for town, orders, avg_order in con.sql("""
    SELECT customers.town AS town,
           count(*) AS orders,
           round(avg(order_totals.total), 2) AS avg_order
    FROM order_totals
    JOIN orders ON order_totals.order_id = orders.order_id
    JOIN customers ON orders.customer_id = customers.customer_id
    GROUP BY customers.town
    HAVING count(*) >= 1000
    ORDER BY avg_order DESC, town""").fetchall():
    print(f"{town:13} {orders:6,} {avg_order:7.2f}")
~~~

~~~text
26 towns, the first: ('Arecibo', 1262, 34.16)
Toa Baja       1,504   73.75
Carolina       1,543   71.11
Naguabo        1,046   70.79
Trujillo Alto  1,395   70.51
Fajardo        1,035   69.45
Guaynabo       1,606   67.84
San Juan       1,383   66.47
~~~

For (c), the orders a town cannot hold, counted one way at a time:

~~~python
for label, sql in [
    ("guests' orders",
     "SELECT count(*) - count(customer_id) FROM orders"),
    ("orders with no line",
     """SELECT count(*) FROM orders
        LEFT JOIN order_totals ON orders.order_id = order_totals.order_id
        WHERE order_totals.order_id IS NULL"""),
    ("orders whose customer is missing",
     """SELECT count(*) FROM orders
        LEFT JOIN customers ON orders.customer_id = customers.customer_id
        WHERE orders.customer_id IS NOT NULL
          AND customers.customer_id IS NULL"""),
    ("customers with town NULL",
     "SELECT count(*) - count(town) FROM customers"),
    ("customers whose town is missing",
     """SELECT count(*) FROM customers
        LEFT JOIN towns ON customers.town = towns.town
        WHERE customers.town IS NOT NULL AND towns.town IS NULL"""),
    ("towns with region NULL",
     "SELECT count(*) - count(region) FROM towns")]:
    print(f"{label:33} {con.sql(sql).fetchone()[0]:5,}")
~~~

~~~text
guests' orders                    1,574
orders with no line                   0
orders whose customer is missing      0
customers with town NULL              0
customers whose town is missing       0
towns with region NULL                0
~~~
</details>

**(a)** 26 towns, Arecibo first with 1,262 and 34.16. Both numbers are over lines: the join has one row for each line,
so `count(*)` counts a town's lines and `HAVING` keeps the towns with 1,000 lines, and the average is the average
line. **(b)** Seven towns, Toa Baja first with 1,504 orders and an average order of 73.75; each row of `order_totals` is
an order, so the count and the average are over orders. **(c)** The guests' 1,574 orders: no customer, so no town.
Only they: every other way an order could miss a town counts 0 on the shop.
<!-- #endregion -->

## Summary

- `GROUP BY` makes one row for each group: by year, 7,000, 8,500 and 10,000 orders; by region, six regions and the
  `NULL` group; by department and year, twelve groups.
- `count(*)` counts a group's rows, `count(customer_id)` those with a customer, `count(DISTINCT customer_id)` each
  customer once: 7,000, 6,560 and 1,013 in 2023.
- `GROUP BY` puts the `NULL`s in one group: the guests' 1,574 orders, which passed `HAVING count(*) >= 50` and
  `HAVING count(*) < 3000` as any group does. It is no customer and no region; `WHERE customer_id IS NOT NULL` keeps it
  out.
- A condition on rows goes in `WHERE`, a condition on a group's aggregate in `HAVING`. In Step 2, `ordered_on` in
  `HAVING` was refused: it was neither grouped nor aggregated.
- `avg(spent)` is `sum(spent) / count(spent)`, 296.56 over 2,272 buyers; `avg(coalesce(spent, 0))` is over all 3,000
  customers, 224.60. Choose the one whose rows the question names.
- An average is at the grain of its rows: 31.94 over lines, 69.96 over orders, made first as the table
  `order_totals`. Ranking towns by lines put 26 towns and Arecibo first; by orders, 7 towns and Toa Baja.
- pandas' `groupby` leaves the missing key out unless `dropna=False`, and `.mean()` skips a missing value as `avg`
  skips `NULL`. pandas prints a missing value `None` in a text column (`region`), `NaN` in a column of decimals
  (`spent`). Lesson 13 ranks rows inside each group.

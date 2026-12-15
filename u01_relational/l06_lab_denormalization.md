---
title: "Lab: Denormalization: the Cost of Reads and Writes, and the Star Schema"
unit: "I"
lesson: 6
type: lab
tags: [denormalization, star schema, fact table, dimension, JOIN, GROUP BY, SUM, INSERT INTO SELECT, SQL, shop, duckdb]
difficulty: introductory
duration: "80 mins"
---

# Lab: Denormalization: the Cost of Reads and Writes, and the Star Schema

**Goal:** load the shop, eight tables in third normal form, and count what its design costs: the tables a question must
read, through chains of joins; then build a star schema from the same tables, ask it the same questions, and count the
rows a change must touch in each design. This lab goes with the concept page
[Denormalization: the Cost of Reads and Writes, and the Star Schema](l06_concept_denormalization.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 asks questions of the normalized shop, Step 2 builds a star schema from it, Step 3 asks the same questions on the star and on a wide table, and the two exercises of *Your Turn* count what a change costs and judge a stored price. Before a cell that counts tables or rows, write in a text cell what you expect; then run it. A cell that creates or fills a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top. In class you run Setup, Step 1 and Step 2; Step 3 and *Your Turn* are for afterwards.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u01_relational/l06_lab_denormalization.ipynb)

## Setup

The first cell installs `jupysql`, which lets a cell hold SQL. Run it once in each session.

```python
%pip install -q jupysql==0.11.1
```

The second cell brings the tools and opens a DuckDB database, `con`. It prints nothing.

```python
%%capture
from pathlib import Path

import duckdb
import requests

con = duckdb.connect()          # a database in memory: it ends with the session
%load_ext sql
%config SqlMagic.feedback = 0
%config SqlMagic.displaycon = False
%sql con --alias shop
```

The third cell creates the shop's eight tables, each with its key and the foreign keys that point to the tables it
needs. `SHOW TABLES` lists them. A price is a `DECIMAL(8, 2)`: a number of up to 8 digits, 2 of them after the point.

```python
%%sql
CREATE TABLE regions (region VARCHAR PRIMARY KEY);
CREATE TABLE towns (
    town   VARCHAR PRIMARY KEY,
    region VARCHAR REFERENCES regions (region)
);
CREATE TABLE departments (department VARCHAR PRIMARY KEY);
CREATE TABLE categories (
    category   VARCHAR PRIMARY KEY,
    department VARCHAR REFERENCES departments (department)
);
CREATE TABLE customers (
    customer_id INTEGER PRIMARY KEY,
    name        VARCHAR,
    town        VARCHAR REFERENCES towns (town),
    joined_on   DATE
);
CREATE TABLE products (
    product_id INTEGER PRIMARY KEY,
    name       VARCHAR,
    category   VARCHAR REFERENCES categories (category),
    price      DECIMAL(8, 2),
    added_on   DATE
);
CREATE TABLE orders (
    order_id    INTEGER PRIMARY KEY,
    customer_id INTEGER REFERENCES customers (customer_id),
    ordered_on  DATE
);
CREATE TABLE order_items (
    order_id   INTEGER REFERENCES orders (order_id),
    line       INTEGER,
    product_id INTEGER REFERENCES products (product_id),
    quantity   INTEGER,
    price_paid DECIMAL(8, 2),
    PRIMARY KEY (order_id, line)
);
SHOW TABLES
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------------+
|     name    |
+-------------+
|  categories |
|  customers  |
| departments |
| order_items |
|    orders   |
|   products  |
|   regions   |
|    towns    |
+-------------+
~~~
</details>

The eight tables exist and hold no rows yet.
<!-- #endregion -->

The fourth cell fills them from the shop's files, one table after another, each after the tables it points to, so that
every foreign key finds its row. It prints the rows of each table.

```python
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/shop"
TABLES = ["regions", "towns", "departments", "categories",
          "customers", "products", "orders", "order_items"]
for name in TABLES:                      # each after the tables it points to
    path = Path(f"data/shop/{name}.csv")
    if not path.exists():                # on Colab: from the course's site
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path = Path(f"/tmp/{name}.csv")
        path.write_bytes(reply.content)
    con.read_csv(str(path)).insert_into(name)
    n = con.sql(f"SELECT COUNT(*) FROM {name}").fetchone()[0]
    print(f"{name:12} {n:6,} rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
regions           6 rows
towns            30 rows
departments       4 rows
categories       12 rows
customers     3,000 rows
products        120 rows
orders       25,500 rows
order_items  55,846 rows
~~~
</details>

Three years of orders, 2023 to 2025: 25,500 orders with 55,846 lines.
<!-- #endregion -->

The shop's tables, as schema lines:

~~~text
regions(region PK)
towns(town PK, region FK -> regions)
departments(department PK)
categories(category PK, department FK -> departments)
customers(customer_id PK, name, town FK -> towns, joined_on)
products(product_id PK, name, category FK -> categories, price, added_on)
orders(order_id PK, customer_id FK -> customers, ordered_on)
order_items(order_id PK FK -> orders, line PK,
  product_id FK -> products, quantity, price_paid)
~~~

The tables are in third normal form: `town -> region` and `category -> department` have tables of their own. A guest's
order has `NULL` in `customer_id`. `products.price` is today's price; `order_items.price_paid` is the price on the
order's day. **Revenue** is the sum of `quantity` times `price_paid`. A cell that creates or fills a table runs once:
to repeat it, restart the session and run the lab from the top.

The shop is invented for this course: no person in it is real. Its notes on its data are in the file
`u01_relational/data/shop.provenance.txt` of the course's repository, next to the folder `shop/` of the eight CSV files.

## Step 1: Questions on the normalized shop

A question that names a department needs the department of each line's product. The line knows only its `product_id`;
the product knows its category; the category knows its department. The next cell follows that path, a chain of two
joins over three tables, and adds up the revenue of each department over the three years.

```python
%%sql
SELECT categories.department,
       SUM(order_items.quantity * order_items.price_paid) AS revenue
FROM order_items
JOIN products ON order_items.product_id = products.product_id
JOIN categories ON products.category = categories.category
GROUP BY categories.department
ORDER BY revenue DESC
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+-----------+
| department |  revenue  |
+------------+-----------+
|    Art     | 507850.43 |
|    Tech    | 479632.80 |
|   Office   | 416446.66 |
|   School   | 380033.51 |
+------------+-----------+
~~~
</details>

Art brought the most revenue over the three years, 507850.43. Each join adds one table to the chain, and its `ON`
names the column of the table before it and the key of the new one: the cost of this question is three tables read.
<!-- #endregion -->

### Your part: revenue by region

**(a)** Revenue by region in 2025. Before you write it, write in a text cell how many tables the query must read, and
how many joins it needs: a line knows its order, and the region is in `towns`. Then uncomment the cell, complete it,
and run it, the largest revenue first.

```python
# %%sql
# SELECT towns.region,
#        SUM(order_items.quantity * order_items.price_paid) AS revenue
# FROM order_items
# JOIN orders ON order_items.order_id = orders.order_id
# JOIN customers ON ____ = ____
# JOIN towns ON ____ = ____
# WHERE orders.ordered_on >= '2025-01-01' AND orders.ordered_on < '2026-01-01'
# GROUP BY towns.region
# ORDER BY ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT towns.region,
       SUM(order_items.quantity * order_items.price_paid) AS revenue
FROM order_items
JOIN orders ON order_items.order_id = orders.order_id
JOIN customers ON orders.customer_id = customers.customer_id
JOIN towns ON customers.town = towns.town
WHERE orders.ordered_on >= '2025-01-01' AND orders.ordered_on < '2026-01-01'
GROUP BY towns.region
ORDER BY revenue DESC
~~~

~~~text
+---------+-----------+
|  region |  revenue  |
+---------+-----------+
|  Metro  | 203982.26 |
|   East  | 123669.78 |
| Central | 103808.41 |
|  North  |  87721.27 |
|  South  |  86547.49 |
|   West  |  68061.64 |
+---------+-----------+
~~~

The query reads 4 tables through 3 joins: `order_items` to `orders` for the date and the customer, `customers`
for the town, `towns` for the region. Metro leads with 203982.26.
</details>
<!-- #endregion -->

**(b)** Write the revenue of every line of 2025 from `order_items` and `orders` alone, with no region. Does it equal the
sum of the six rows of (a)?

```python
# %%sql
# SELECT SUM(____) AS revenue
# FROM order_items
# JOIN orders ON ____ = ____
# WHERE ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT SUM(order_items.quantity * order_items.price_paid) AS revenue
FROM order_items
JOIN orders ON order_items.order_id = orders.order_id
WHERE orders.ordered_on >= '2025-01-01' AND orders.ordered_on < '2026-01-01'
~~~

~~~text
+-----------+
|  revenue  |
+-----------+
| 715192.79 |
+-----------+
~~~

No. Every line of 2025 adds up to 715192.79, and the six regions of (a) to 673790.85: (a) leaves out 41401.94 of
revenue.
</details>
<!-- #endregion -->

**(c)** Count the guests' orders of 2025, their lines and their revenue. Why does (a) leave them out, with no error?

```python
# %%sql
# SELECT COUNT(DISTINCT orders.order_id) AS n_orders,
#        COUNT(*) AS n_lines,
#        SUM(order_items.quantity * order_items.price_paid) AS revenue
# FROM order_items
# JOIN orders ON order_items.order_id = orders.order_id
# WHERE orders.ordered_on >= '2025-01-01' AND orders.ordered_on < '2026-01-01'
#   AND ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT COUNT(DISTINCT orders.order_id) AS n_orders,
       COUNT(*) AS n_lines,
       SUM(order_items.quantity * order_items.price_paid) AS revenue
FROM order_items
JOIN orders ON order_items.order_id = orders.order_id
WHERE orders.ordered_on >= '2025-01-01' AND orders.ordered_on < '2026-01-01'
  AND orders.customer_id IS NULL
~~~

~~~text
+----------+---------+----------+
| n_orders | n_lines | revenue  |
+----------+---------+----------+
|   606    |   1282  | 41401.94 |
+----------+---------+----------+
~~~

The guests' 606 orders of 2025 have 1282 lines and 41401.94 of revenue: the difference of (b). Their `customer_id` is
`NULL`, and a `NULL` finds no partner at the join with `customers`. An inner join keeps only the rows that find one,
so these lines drop out of (a) and no error says so.

The orders are counted through their lines. That misses no order, since every order has a line: the shop has as many
orders as order numbers in `order_items`.

~~~python
%%sql
SELECT COUNT(*) AS n FROM orders
~~~

~~~text
+-------+
|   n   |
+-------+
| 25500 |
+-------+
~~~

~~~python
%%sql
SELECT COUNT(DISTINCT order_id) AS n FROM order_items
~~~

~~~text
+-------+
|   n   |
+-------+
| 25500 |
+-------+
~~~
</details>
<!-- #endregion -->

## Step 2: Building the star

A **star schema** keeps one **fact table**, here a row for each order line, with the numbers to add up, and around it
a **dimension** table for each thing a question groups by: here the customer and the product. Each dimension copies on
purpose what the normalized tables keep apart, so that a question reaches it with one join. Both are filled from the
normalized tables with `INSERT INTO ... SELECT`, whose `SELECT` may join.

The next cell builds `dim_customer`. One row is one customer, a **member** of the dimension: `customer_id`, the name
(called `customer_name` here) and the town come from `customers`; the region comes from `towns`, through the join on
the town. The last row, 0, is the **unknown member**: a guest's order has no customer, and the fact table will give its
lines the customer 0, so that they too find a row, with the town and region `Unknown`.

```python
%%sql
CREATE TABLE dim_customer (
    customer_id   INTEGER PRIMARY KEY,
    customer_name VARCHAR,
    town          VARCHAR,
    region        VARCHAR
);
INSERT INTO dim_customer
SELECT customers.customer_id, customers.name, customers.town, towns.region
FROM customers
JOIN towns ON customers.town = towns.town;
INSERT INTO dim_customer VALUES (0, 'Guest', 'Unknown', 'Unknown');
SELECT * FROM dim_customer ORDER BY customer_id LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------------+---------------+---------+---------+
| customer_id | customer_name |   town  |  region |
+-------------+---------------+---------+---------+
|      0      |     Guest     | Unknown | Unknown |
|      1      | Bianca Medina |  Coamo  |  South  |
|      2      | Valeria Pagan | Yabucoa |   East  |
+-------------+---------------+---------+---------+
~~~
</details>

Customer 1 lives in Coamo, and the row says that Coamo is in the South. Every customer of Coamo says it again: the fact
`town -> region`, kept once in `towns`, now has a copy in each customer's row, as in Lesson 5. Here the copy is stored
on purpose.
<!-- #endregion -->

The next cell builds `fact_sales`. One row is one order line, the same key as `order_items`. `order_id`, `line`,
`product_id` and `quantity` come from `order_items`; `ordered_on` and `customer_id` from `orders`.
`COALESCE(orders.customer_id, 0)` gives the first value that is not `NULL`: a customer's number, or 0 for a guest.
`amount` is `quantity` times `price_paid`, the price on the order's day. The statement declares no foreign key: the
table `dim_product` it would point to does not exist yet (you build it in (b)), and (c) checks with joins that every
fact finds its member.

```python
%%sql
CREATE TABLE fact_sales (
    order_id    INTEGER,
    line        INTEGER,
    ordered_on  DATE,
    customer_id INTEGER,
    product_id  INTEGER,
    quantity    INTEGER,
    amount      DECIMAL(10, 2),
    PRIMARY KEY (order_id, line)
);
INSERT INTO fact_sales
SELECT order_items.order_id, order_items.line, orders.ordered_on,
       COALESCE(orders.customer_id, 0), order_items.product_id,
       order_items.quantity, order_items.quantity * order_items.price_paid
FROM order_items
JOIN orders ON order_items.order_id = orders.order_id;
SELECT * FROM fact_sales ORDER BY order_id, line LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+----------+------+------------+-------------+------------+----------+--------+
| order_id | line | ordered_on | customer_id | product_id | quantity | amount |
+----------+------+------------+-------------+------------+----------+--------+
|    1     |  1   | 2023-01-01 |     958     |     82     |    1     | 15.99  |
|    1     |  2   | 2023-01-01 |     958     |     87     |    1     |  9.99  |
|    1     |  3   | 2023-01-01 |     958     |     74     |    1     | 23.99  |
+----------+------+------------+-------------+------------+----------+--------+
~~~
</details>

The first three lines of order 1 are three rows of the fact table, each with the date and the customer of its order. The fact
holds keys, a date and numbers: no name, town, region, category or price.
<!-- #endregion -->

### Your part: the product dimension

**(a)** In a text cell, state the **grain** of `fact_sales` (what one row is), its **measures** (the numbers a
question adds up) and its dimensions.

<!-- #region -->
<details><summary>Answer</summary>

The grain: one row for each order line. The measures: `quantity` and `amount`. The dimensions: the customer and the
product. As schema lines, the star the lab builds:

~~~text
dim_customer(customer_id PK, customer_name, town, region)
dim_product(product_id PK, product_name, category, department, price)
fact_sales(order_id PK, line PK, ordered_on,
  customer_id FK -> dim_customer, product_id FK -> dim_product,
  quantity, amount)
~~~

The lines mark each dimension's key with `FK`, as the design means it, though the lab's statement declares no foreign
key.
</details>
<!-- #endregion -->

**(b)** Write `dim_product`, with the columns `product_id` (its key), `product_name`, `category`, `department` and
`price`, and fill it from `products` and `categories`. Then count the rows of the star's three tables.

```python
# %%sql
# CREATE TABLE dim_product (
#     product_id   INTEGER PRIMARY KEY,
#     product_name VARCHAR,
#     category     VARCHAR,
#     department   VARCHAR,
#     price        DECIMAL(8, 2)
# );
# INSERT INTO dim_product
# SELECT products.product_id, products.name, products.category,
#        ____, products.price
# FROM products
# JOIN ____ ON ____ = ____;
# SELECT * FROM dim_product ORDER BY product_id LIMIT 3
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
CREATE TABLE dim_product (
    product_id   INTEGER PRIMARY KEY,
    product_name VARCHAR,
    category     VARCHAR,
    department   VARCHAR,
    price        DECIMAL(8, 2)
);
INSERT INTO dim_product
SELECT products.product_id, products.name, products.category,
       categories.department, products.price
FROM products
JOIN categories ON products.category = categories.category;
SELECT * FROM dim_product ORDER BY product_id LIMIT 3
~~~

~~~text
+------------+------------------+------------------+------------+-------+
| product_id |   product_name   |     category     | department | price |
+------------+------------------+------------------+------------+-------+
|     1      |     Gel pen      | Pens and pencils |   School   |  2.50 |
|     2      | Gel pen, premium | Pens and pencils |   School   |  5.59 |
|     3      |  Ballpoint pen   | Pens and pencils |   School   |  4.99 |
+------------+------------------+------------------+------------+-------+
~~~

The rows of the three tables, one query each:

~~~python
%%sql
SELECT COUNT(*) AS n FROM dim_customer
~~~

~~~text
+------+
|  n   |
+------+
| 3001 |
+------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM dim_product
~~~

~~~text
+-----+
|  n  |
+-----+
| 120 |
+-----+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM fact_sales
~~~

~~~text
+-------+
|   n   |
+-------+
| 55846 |
+-------+
~~~

`dim_customer` has 3,001 rows, the 3,000 customers and the unknown member; `dim_product` has a row for each of the 120
products; `fact_sales` has a row for each of the 55,846 order lines.
</details>
<!-- #endregion -->

**Before going on.** The rest of the lab reads `dim_product`. Run the next cell whether or not your cell worked: its
first statement removes any `dim_product` your cell made (`DROP TABLE` is Lesson 7's), and the rest builds it as the
solution does.

```python
%%sql
DROP TABLE IF EXISTS dim_product;
CREATE TABLE dim_product (
    product_id   INTEGER PRIMARY KEY,
    product_name VARCHAR,
    category     VARCHAR,
    department   VARCHAR,
    price        DECIMAL(8, 2)
);
INSERT INTO dim_product
SELECT products.product_id, products.name, products.category,
       categories.department, products.price
FROM products
JOIN categories ON products.category = categories.category;
SELECT * FROM dim_product ORDER BY product_id LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+------------------+------------------+------------+-------+
| product_id |   product_name   |     category     | department | price |
+------------+------------------+------------------+------------+-------+
|     1      |     Gel pen      | Pens and pencils |   School   |  2.50 |
|     2      | Gel pen, premium | Pens and pencils |   School   |  5.59 |
|     3      |  Ballpoint pen   | Pens and pencils |   School   |  4.99 |
+------------+------------------+------------------+------------+-------+
~~~
</details>
<!-- #endregion -->

**(c)** Count the rows of `fact_sales` joined to `dim_customer`, then joined to `dim_product`. Does each fact find its
member? Then count the rows of the first join whose `dim_customer.customer_id <> 0`: how many rows would that join give
if `dim_customer` had no row 0?

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM fact_sales
# JOIN dim_customer ON ____ = ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT COUNT(*) AS n
FROM fact_sales
JOIN dim_customer ON fact_sales.customer_id = dim_customer.customer_id
~~~

~~~text
+-------+
|   n   |
+-------+
| 55846 |
+-------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM fact_sales
JOIN dim_product ON fact_sales.product_id = dim_product.product_id
~~~

~~~text
+-------+
|   n   |
+-------+
| 55846 |
+-------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM fact_sales
JOIN dim_customer ON fact_sales.customer_id = dim_customer.customer_id
WHERE dim_customer.customer_id <> 0
~~~

~~~text
+-------+
|   n   |
+-------+
| 52427 |
+-------+
~~~

Yes: each join gives the 55,846 rows of the fact table, so every fact finds its member in both dimensions. With no row
0, the first join would give 52,427 rows: the 3,419 lines of the guests' orders, over the three years, would be lost,
as in Step 1 (a).
</details>
<!-- #endregion -->

## Step 3: The same questions on the star

This step asks for revenue by region, then by region and department, on the star and on a wide table built from it,
and counts the tables each query reads.

### Your part: the star, the normalized tables and the wide table

**(a)** Revenue by region in 2025 on the star, the largest first. How many tables does it read? Against Step 1 (a),
what is the extra row?

```python
# %%sql
# SELECT dim_customer.region, SUM(____) AS revenue
# FROM fact_sales
# JOIN dim_customer ON ____ = ____
# WHERE fact_sales.ordered_on >= '2025-01-01'
#   AND fact_sales.ordered_on < '2026-01-01'
# GROUP BY ____
# ORDER BY revenue DESC
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT dim_customer.region, SUM(fact_sales.amount) AS revenue
FROM fact_sales
JOIN dim_customer ON fact_sales.customer_id = dim_customer.customer_id
WHERE fact_sales.ordered_on >= '2025-01-01' AND fact_sales.ordered_on < '2026-01-01'
GROUP BY dim_customer.region
ORDER BY revenue DESC
~~~

~~~text
+---------+-----------+
|  region |  revenue  |
+---------+-----------+
|  Metro  | 203982.26 |
|   East  | 123669.78 |
| Central | 103808.41 |
|  North  |  87721.27 |
|  South  |  86547.49 |
|   West  |  68061.64 |
| Unknown |  41401.94 |
+---------+-----------+
~~~

Two tables, one join. Each of the six regions has the revenue of Step 1 (a), to the cent. The extra row, Unknown with
41401.94, holds the guests: the difference that Step 1 (b) found.
</details>
<!-- #endregion -->

**(b)** Revenue by region and department in 2025, on both designs, ordered by region and department. A `%%sql` cell
shows 10 rows, and these results are longer: the next cell raises the limit to 30, for the rest of the session.

```python
%config SqlMagic.displaylimit = 30
```

On the normalized tables, add to Step 1 (a)'s chain the joins that reach the department. On the star, add one join. How
many tables does each query read, how many rows does each give, and which rows differ?

```python
# %%sql
# SELECT towns.region, categories.department,
#        SUM(order_items.quantity * order_items.price_paid) AS revenue
# FROM order_items
# JOIN orders ON order_items.order_id = orders.order_id
# JOIN customers ON orders.customer_id = customers.customer_id
# JOIN towns ON customers.town = towns.town
# JOIN ____ ON ____ = ____
# JOIN ____ ON ____ = ____
# WHERE orders.ordered_on >= '2025-01-01' AND orders.ordered_on < '2026-01-01'
# GROUP BY towns.region, categories.department
# ORDER BY towns.region, categories.department
```

```python
# %%sql
# SELECT dim_customer.region, dim_product.department,
#        SUM(fact_sales.amount) AS revenue
# FROM fact_sales
# JOIN dim_customer ON fact_sales.customer_id = dim_customer.customer_id
# JOIN ____ ON ____ = ____
# WHERE fact_sales.ordered_on >= '2025-01-01'
#   AND fact_sales.ordered_on < '2026-01-01'
# GROUP BY ____
# ORDER BY ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT towns.region, categories.department,
       SUM(order_items.quantity * order_items.price_paid) AS revenue
FROM order_items
JOIN orders ON order_items.order_id = orders.order_id
JOIN customers ON orders.customer_id = customers.customer_id
JOIN towns ON customers.town = towns.town
JOIN products ON order_items.product_id = products.product_id
JOIN categories ON products.category = categories.category
WHERE orders.ordered_on >= '2025-01-01' AND orders.ordered_on < '2026-01-01'
GROUP BY towns.region, categories.department
ORDER BY towns.region, categories.department
~~~

~~~text
+---------+------------+----------+
|  region | department | revenue  |
+---------+------------+----------+
| Central |    Art     | 30287.62 |
| Central |   Office   | 24733.57 |
| Central |   School   | 21494.27 |
| Central |    Tech    | 27292.95 |
|   East  |    Art     | 35557.75 |
|   East  |   Office   | 28528.97 |
|   East  |   School   | 24723.53 |
|   East  |    Tech    | 34859.53 |
|  Metro  |    Art     | 56239.80 |
|  Metro  |   Office   | 48724.60 |
|  Metro  |   School   | 43278.54 |
|  Metro  |    Tech    | 55739.32 |
|  North  |    Art     | 23841.56 |
|  North  |   Office   | 20039.16 |
|  North  |   School   | 19837.95 |
|  North  |    Tech    | 24002.60 |
|  South  |    Art     | 25082.94 |
|  South  |   Office   | 18974.28 |
|  South  |   School   | 18792.86 |
|  South  |    Tech    | 23697.41 |
|   West  |    Art     | 19491.37 |
|   West  |   Office   | 14670.25 |
|   West  |   School   | 14859.85 |
|   West  |    Tech    | 19040.17 |
+---------+------------+----------+
~~~

~~~python
%%sql
SELECT dim_customer.region, dim_product.department,
       SUM(fact_sales.amount) AS revenue
FROM fact_sales
JOIN dim_customer ON fact_sales.customer_id = dim_customer.customer_id
JOIN dim_product ON fact_sales.product_id = dim_product.product_id
WHERE fact_sales.ordered_on >= '2025-01-01' AND fact_sales.ordered_on < '2026-01-01'
GROUP BY dim_customer.region, dim_product.department
ORDER BY dim_customer.region, dim_product.department
~~~

~~~text
+---------+------------+----------+
|  region | department | revenue  |
+---------+------------+----------+
| Central |    Art     | 30287.62 |
| Central |   Office   | 24733.57 |
| Central |   School   | 21494.27 |
| Central |    Tech    | 27292.95 |
|   East  |    Art     | 35557.75 |
|   East  |   Office   | 28528.97 |
|   East  |   School   | 24723.53 |
|   East  |    Tech    | 34859.53 |
|  Metro  |    Art     | 56239.80 |
|  Metro  |   Office   | 48724.60 |
|  Metro  |   School   | 43278.54 |
|  Metro  |    Tech    | 55739.32 |
|  North  |    Art     | 23841.56 |
|  North  |   Office   | 20039.16 |
|  North  |   School   | 19837.95 |
|  North  |    Tech    | 24002.60 |
|  South  |    Art     | 25082.94 |
|  South  |   Office   | 18974.28 |
|  South  |   School   | 18792.86 |
|  South  |    Tech    | 23697.41 |
| Unknown |    Art     | 12050.50 |
| Unknown |   Office   | 9656.43  |
| Unknown |   School   | 8422.57  |
| Unknown |    Tech    | 11272.44 |
|   West  |    Art     | 19491.37 |
|   West  |   Office   | 14670.25 |
|   West  |   School   | 14859.85 |
|   West  |    Tech    | 19040.17 |
+---------+------------+----------+
~~~

The normalized tables: 6 tables, 24 rows, through five joins. The star: 3 tables, 28 rows, through two joins. The 24 rows of the regions agree to the cent. The four extra rows are Unknown's, one for each department: the
guests' revenue, which the chain through `customers` leaves out.
</details>
<!-- #endregion -->

A **wide table** goes one step further: it stores each fact with every column of its dimensions, so that a question
needs no join at all. The next cell builds `sales_wide` from the star with `CREATE TABLE ... AS SELECT`, which creates
a table with the columns and rows of its `SELECT`; `fact_sales.*` stands for every column of `fact_sales`. Then it
counts the rows.

```python
%%sql
CREATE TABLE sales_wide AS
SELECT fact_sales.*,
       dim_customer.customer_name, dim_customer.town, dim_customer.region,
       dim_product.product_name, dim_product.category,
       dim_product.department, dim_product.price
FROM fact_sales
JOIN dim_customer ON fact_sales.customer_id = dim_customer.customer_id
JOIN dim_product ON fact_sales.product_id = dim_product.product_id;
SELECT COUNT(*) AS n FROM sales_wide
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------+
|   n   |
+-------+
| 55846 |
+-------+
~~~
</details>

`sales_wide` has a row for each fact, 55,846, and 14 columns: the 7 of `fact_sales` and 7 of the dimensions
(`customer_name`, `town`, `region`, `product_name`, `category`, `department`, `price`). Each customer's town and region,
and each product's category, department and price, are now in every row of a line that names them.
<!-- #endregion -->

**(c)** Write (a) on `sales_wide`. How many joins does it need?

```python
# %%sql
# SELECT region, SUM(amount) AS revenue
# FROM ____
# WHERE ____
# GROUP BY region
# ORDER BY revenue DESC
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT region, SUM(amount) AS revenue
FROM sales_wide
WHERE ordered_on >= '2025-01-01' AND ordered_on < '2026-01-01'
GROUP BY region
ORDER BY revenue DESC
~~~

~~~text
+---------+-----------+
|  region |  revenue  |
+---------+-----------+
|  Metro  | 203982.26 |
|   East  | 123669.78 |
| Central | 103808.41 |
|  North  |  87721.27 |
|  South  |  86547.49 |
|   West  |  68061.64 |
| Unknown |  41401.94 |
+---------+-----------+
~~~

None: one table gives the rows of (a). The same question has read four tables, then two, then one.
</details>
<!-- #endregion -->

## Your Turn

Two exercises to do on your own: the rows a change touches in each design, and a stored price that must not follow
today's.

### Exercise 1: What a change costs

Three changes reach the shop. Today Las Piedras is in the region East, and the category Cables is in the department
Tech.

1. Las Piedras moves to the region Central.
2. Cables moves to the department Office.
3. The product on the most lines of `fact_sales` (find it with `ORDER BY n DESC, product_id`) costs more from today.

For each change, predict in a text cell, then count with `COUNT(*)`, the rows it must touch in the normalized table
that holds the fact (`towns`, `categories`, `products`), in the star's dimension, and in `sales_wide`.

4. How many rows of `fact_sales` does any of the three changes touch?
5. Count the rows of `dim_customer`, and the different `customer_id` values of `sales_wide`. How many members are in
   no row of `sales_wide`, and why?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**1. Las Piedras moves to Central.** The region of a town is a column of `towns`, of `dim_customer` and of
`sales_wide`:

~~~python
%%sql
SELECT COUNT(*) AS n FROM towns WHERE town = 'Las Piedras'
~~~

~~~text
+---+
| n |
+---+
| 1 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM dim_customer WHERE town = 'Las Piedras'
~~~

~~~text
+----+
| n  |
+----+
| 92 |
+----+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM sales_wide WHERE town = 'Las Piedras'
~~~

~~~text
+------+
|  n   |
+------+
| 2035 |
+------+
~~~

**2. Cables moves to Office.** The department of a category is a column of `categories`, of `dim_product` and of
`sales_wide`:

~~~python
%%sql
SELECT COUNT(*) AS n FROM categories WHERE category = 'Cables'
~~~

~~~text
+---+
| n |
+---+
| 1 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM dim_product WHERE category = 'Cables'
~~~

~~~text
+----+
| n  |
+----+
| 10 |
+----+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM sales_wide WHERE category = 'Cables'
~~~

~~~text
+------+
|  n   |
+------+
| 2368 |
+------+
~~~

**3. A new price.** First the product on the most lines; the second row shows there is no tie:

~~~python
%%sql
SELECT product_id, COUNT(*) AS n
FROM fact_sales
GROUP BY product_id
ORDER BY n DESC, product_id
LIMIT 2
~~~

~~~text
+------------+------+
| product_id |  n   |
+------------+------+
|     63     | 4626 |
|     31     | 3625 |
+------------+------+
~~~

Product 63 is Acrylic paint. Today's price is a column of `products`, of `dim_product` and of `sales_wide`:

~~~python
%%sql
SELECT COUNT(*) AS n FROM products WHERE product_id = 63
~~~

~~~text
+---+
| n |
+---+
| 1 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM dim_product WHERE product_id = 63
~~~

~~~text
+---+
| n |
+---+
| 1 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM sales_wide WHERE product_id = 63
~~~

~~~text
+------+
|  n   |
+------+
| 4626 |
+------+
~~~

The rows each change touches:

~~~text
change                                  normalized   dimension   sales_wide
Las Piedras moves to the region Central          1          92         2035
Cables moves to the department Office            1          10         2368
product 63 costs more from today                 1           1         4626
~~~

The normalized tables hold each fact once, so each change touches one row. A dimension holds a copy for each of its
members: 92 customers of Las Piedras, 10 products of Cables. The wide table holds a copy for each line, thousands of
rows for each change.

**4.** None. `fact_sales` holds no town, region, category, department or price: its columns are keys, a date and the
two measures. Its `amount` is the quantity times the price paid, which none of the changes alters.

**5.** The counts:

~~~python
%%sql
SELECT COUNT(*) AS n FROM dim_customer
~~~

~~~text
+------+
|  n   |
+------+
| 3001 |
+------+
~~~

~~~python
%%sql
SELECT COUNT(DISTINCT customer_id) AS n FROM sales_wide
~~~

~~~text
+------+
|  n   |
+------+
| 2443 |
+------+
~~~

~~~python
%%sql
SELECT COUNT(DISTINCT customer_id) AS n FROM orders
~~~

~~~text
+------+
|  n   |
+------+
| 2442 |
+------+
~~~

`dim_customer` has 3001 members, `sales_wide` names 2443, and 558 members are in no row of `sales_wide`; the 2443
include the unknown member 0. The 558 are the customers who never ordered. `orders` names 2,442 customers (`COUNT(DISTINCT)` skips the
guests' `NULL`), every order has a line, and so every one of those customers is in `sales_wide`, with row 0 the
2,443rd. A row of `sales_wide` is a sale: the wide table has no place for a customer with no sale, Lesson 5's insert
anomaly. Of the star and the wide table, a change to one of the 558 touches a row of `dim_customer` alone.
</details>
<!-- #endregion -->

### Exercise 2: A price that must not follow

`fact_sales.amount` is the price paid on the order's day, times the quantity. `dim_product.price` is today's price.

**(a)** Write 2024's revenue from `fact_sales.amount`, then from `fact_sales.quantity` times `dim_product.price`. Which
is the shop's revenue, and why?

**(b)** How many products have a 2024 line paid at another price than today's?

**(c)** Do the same two totals for 2025. Do they agree? How many lines of 2025 have an amount other than the quantity
times today's price?

**(d)** A rebuild makes the star again from the normalized tables, as Step 2 did. Should it refresh `amount` from
today's price?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT SUM(fact_sales.amount) AS revenue
FROM fact_sales
WHERE fact_sales.ordered_on >= '2024-01-01' AND fact_sales.ordered_on < '2025-01-01'
~~~

~~~text
+-----------+
|  revenue  |
+-----------+
| 581827.75 |
+-----------+
~~~

~~~python
%%sql
SELECT SUM(fact_sales.quantity * dim_product.price) AS revenue
FROM fact_sales
JOIN dim_product ON fact_sales.product_id = dim_product.product_id
WHERE fact_sales.ordered_on >= '2024-01-01' AND fact_sales.ordered_on < '2025-01-01'
~~~

~~~text
+-----------+
|  revenue  |
+-----------+
| 601652.16 |
+-----------+
~~~

The shop's revenue for 2024 is 581827.75, from `amount`: what the customers paid. Today's price gives 601652.16,
19824.41 more, money that no customer paid in 2024.

**(b)**

~~~python
%%sql
SELECT COUNT(DISTINCT fact_sales.product_id) AS n
FROM fact_sales
JOIN dim_product ON fact_sales.product_id = dim_product.product_id
WHERE fact_sales.ordered_on >= '2024-01-01' AND fact_sales.ordered_on < '2025-01-01'
  AND fact_sales.amount <> fact_sales.quantity * dim_product.price
~~~

~~~text
+----+
| n  |
+----+
| 40 |
+----+
~~~

40 products. The shop's notes on its data, `u01_relational/data/shop.provenance.txt` in the course's repository, say that 40 products cost more from 2025-01-01:
each of them has a line of 2024 paid at the old price.

**(c)**

~~~python
%%sql
SELECT SUM(fact_sales.amount) AS revenue
FROM fact_sales
WHERE fact_sales.ordered_on >= '2025-01-01' AND fact_sales.ordered_on < '2026-01-01'
~~~

~~~text
+-----------+
|  revenue  |
+-----------+
| 715192.79 |
+-----------+
~~~

~~~python
%%sql
SELECT SUM(fact_sales.quantity * dim_product.price) AS revenue
FROM fact_sales
JOIN dim_product ON fact_sales.product_id = dim_product.product_id
WHERE fact_sales.ordered_on >= '2025-01-01' AND fact_sales.ordered_on < '2026-01-01'
~~~

~~~text
+-----------+
|  revenue  |
+-----------+
| 715192.79 |
+-----------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM fact_sales
JOIN dim_product ON fact_sales.product_id = dim_product.product_id
WHERE fact_sales.ordered_on >= '2025-01-01' AND fact_sales.ordered_on < '2026-01-01'
  AND fact_sales.amount <> fact_sales.quantity * dim_product.price
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

They agree, 715192.79, and no line of 2025 differs: every line of 2025 was paid at today's price. In 2024 the two
totals differ, because 40 prices have moved since those sales.

**(d)** No. The price paid is a fact of the line, recorded with the sale as it was at that moment: it is no copy of
today's price, and it must not follow it. A rebuild takes `amount` from `price_paid`, as Step 2's cell does, and so
gives every line the same amount again. A copy such as a customer's region must follow its source; this value must not.
</details>
<!-- #endregion -->

## Summary

- On the normalized shop, revenue by region in 2025 reads four tables through a chain of three joins. The inner joins
  drop the guests' lines without an error: a `NULL` `customer_id` finds no partner, and 41401.94 of 2025's 715192.79
  is left out.
- The star schema has one fact table, `fact_sales`, at the grain of one row for each order line, with the measures
  `quantity` and `amount`, and two dimensions, `dim_customer` and `dim_product`. `INSERT INTO ... SELECT` with joins
  fills them from the normalized tables, and the unknown member 0 gives every guest's line a member.
- On the star the same question reads two tables, gives each region the same revenue and adds the guests under Unknown.
  By region and department, the star reads three tables against six and gives 28 rows against 24. The wide table
  answers with no join.
- The copies that spare the joins cost rows at each change: moving Las Piedras to Central touches 1 row of `towns`, 92 of
  `dim_customer`, 2035 of `sales_wide`, and none of `fact_sales`. The wide table cannot hold the 558 customers who never
  ordered.
- `amount` is a value of its moment: 2024's revenue is 581827.75, and today's prices would say 601652.16. A rebuild
  copies the price paid as it is.
- Here a cost is counted, in tables read and rows touched, never measured; Lesson 16 measures it.

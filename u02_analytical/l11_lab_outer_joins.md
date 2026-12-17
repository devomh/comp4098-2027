---
title: "Lab: Outer Joins: Keeping the Rows with No Partner"
unit: "II"
lesson: 11
type: lab
tags: [outer join, LEFT JOIN, RIGHT JOIN, FULL JOIN, IS NULL, COUNT, coalesce, alias, SQL, shop, duckdb]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Outer Joins: Keeping the Rows with No Partner

**Goal:** on the shop, count what each outer join keeps beside the inner join, find the rows with no partner and
count them as zero, see what a condition does in `ON` and in `WHERE`, keep the rows through a chain of joins, read one
table twice, and answer two questions about the shop's buyers and its December. This lab goes with the concept page
[Outer Joins: Keeping the Rows with No Partner](l11_concept_outer_joins.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 counts the left, right and full joins on the shop, Step 2 finds the rows with no partner and counts them as zero, Step 3 puts a condition in `ON` and in `WHERE`, Step 4 joins a chain, Step 5 reads one table twice, and the two exercises of *Your Turn* compare two years' buyers and list December's revenue. Each Step runs a given cell; then you predict, in a text cell, what your own query will print, and run it. A cell that creates a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top. In class: the Setup and Steps 1 and 3; Steps 2, 4 and 5 and the two exercises are for afterwards.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u02_analytical/l11_lab_outer_joins.ipynb)

## Setup

As in Lessons 9 and 10, SQL runs from Python: `con.sql("...")` returns a result the program keeps using. The data is
the shop of Lesson 6, five of its tables, read into a DuckDB database in memory. DuckDB guesses each column's type
from the file, and no key is declared: each key holds in the files. There is nothing to install: DuckDB is on Colab.

```python
from pathlib import Path

import duckdb
import requests

FOLDER = Path("../u01_relational/data/shop")        # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/shop"     # on Colab: the course's site
con = duckdb.connect()                              # a database in memory
for name in ["customers", "categories", "products", "orders", "order_items"]:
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
customers     3,000 rows
categories       12 rows
products        120 rows
orders       25,500 rows
order_items  55,846 rows
~~~
</details>

The five tables, as schema lines, as Lesson 6 printed them:

~~~text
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

## Step 1: Left, right and full on the shop

An inner join keeps only the pairs: a customer with no order is not in it. `LEFT JOIN` keeps every customer: a
customer with no partner in `orders` is kept once, with `NULL` in every column of `orders`. Python prints `NULL` as
`None`. The cell counts both joins, then lists the left join's rows for customers 2 and 7.

```python
inner = con.sql("""
    SELECT count(*)
    FROM customers
    JOIN orders ON customers.customer_id = orders.customer_id""").fetchone()[0]
left = con.sql("""
    SELECT count(*)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id""").fetchone()[0]
print(f"inner join {inner:6,} rows")
print(f"left join  {left:6,} rows, {left - inner} more")

rows = con.sql("""
    SELECT customers.customer_id, customers.name, orders.order_id, orders.ordered_on
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    WHERE customers.customer_id IN (2, 7)
    ORDER BY customers.customer_id""").fetchall()
for customer_id, name, order_id, ordered_on in rows:
    print(customer_id, name, order_id, ordered_on)  # NULL is None in Python
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
inner join 23,926 rows
left join  24,484 rows, 558 more
2 Valeria Pagan 21218 2025-08-13
7 Jorge Flores None None
~~~
</details>

The left join has 558 rows more than the inner join: one for each customer who never ordered. Customer 2, Valeria
Pagan, has one order, so she has one row in each join. Customer 7, Jorge Flores, has none: the inner join leaves him
out, and the left join keeps him in one row whose order columns are `None`, Python's `NULL`.
<!-- #endregion -->

### Your part: products, and the guests' orders

**(a)** Each line of `order_items` names one product. Predict, in a text cell, the rows of `products JOIN order_items`
and of `products LEFT JOIN order_items`; then count them, with the lines of `order_items` beside them. How many
products have no line?

```python
# n = con.sql("SELECT count(*) FROM order_items").fetchone()[0]
# print(f"order_items                 {n:6,} rows")
# n = con.sql("""
#     SELECT count(*)
#     FROM products
#     JOIN order_items ON ____""").fetchone()[0]
# print(f"products JOIN order_items   {n:6,} rows")
# n = con.sql("""
#     SELECT count(*)
#     FROM products
#     ____ order_items ON ____""").fetchone()[0]
# print(f"products LEFT JOIN ...      {n:6,} rows")
```

**(b)** Count the guests' orders (`WHERE customer_id IS NULL`). From that count and the cell's two numbers, predict
the rows of `customers RIGHT JOIN orders` and of `customers FULL JOIN orders`; then run both.

```python
# n = con.sql("SELECT count(*) FROM orders WHERE ____").fetchone()[0]
# print(f"guests' orders:  {n:6,}")
# n = con.sql("""
#     SELECT count(*)
#     FROM customers
#     ____ orders ON customers.customer_id = orders.customer_id""").fetchone()[0]
# print(f"right join:      {n:6,} rows")
# n = con.sql("""
#     SELECT count(*)
#     FROM customers
#     ____ orders ON customers.customer_id = orders.customer_id""").fetchone()[0]
# print(f"full join:       {n:6,} rows")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
n = con.sql("SELECT count(*) FROM order_items").fetchone()[0]
print(f"order_items                 {n:6,} rows")
n = con.sql("""
    SELECT count(*)
    FROM products
    JOIN order_items ON products.product_id = order_items.product_id""").fetchone()[0]
print(f"products JOIN order_items   {n:6,} rows")
n = con.sql("""
    SELECT count(*)
    FROM products
    LEFT JOIN order_items ON products.product_id = order_items.product_id""").fetchone()[0]
print(f"products LEFT JOIN ...      {n:6,} rows")

n = con.sql("SELECT count(*) FROM orders WHERE customer_id IS NULL").fetchone()[0]
print(f"guests' orders:  {n:6,}")
n = con.sql("""
    SELECT count(*)
    FROM customers
    RIGHT JOIN orders ON customers.customer_id = orders.customer_id""").fetchone()[0]
print(f"right join:      {n:6,} rows")
n = con.sql("""
    SELECT count(*)
    FROM customers
    FULL JOIN orders ON customers.customer_id = orders.customer_id""").fetchone()[0]
print(f"full join:       {n:6,} rows")
~~~

~~~text
order_items                 55,846 rows
products JOIN order_items   55,846 rows
products LEFT JOIN ...      55,850 rows
guests' orders:   1,574
right join:      25,500 rows
full join:       26,058 rows
~~~
</details>

**(a)** The inner join has the 55,846 rows of `order_items`: each line names a product of the table, and a
`product_id` names one product, so each line has one partner. The left join has 4 rows more: 4 products have no line,
each kept once. **(b)** 1,574 orders are guests'. The right join keeps every order: the 23,926 pairs and the 1,574
guests' orders, 25,500 rows, the rows of `orders`, because each order has at most one customer. The full join keeps
those and the 558 customers with no order: 23,926 + 1,574 + 558 = 26,058.
<!-- #endregion -->

## Step 2: No partner, and zero

The rows with no partner are the ones the left join added: they have `NULL` in every column of `orders`. The test is
`IS NULL` on `orders.order_id`, the key: a key is never `NULL` in its own table, so in the join's result it is `NULL`
only on a row with no partner. The cell lists the first three customers with no order, then counts them.

```python
rows = con.sql("""
    SELECT customers.customer_id, customers.name, customers.joined_on
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    WHERE orders.order_id IS NULL
    ORDER BY customers.customer_id
    LIMIT 3""").fetchall()
for customer_id, name, joined_on in rows:
    print(customer_id, name, joined_on)
n = con.sql("""
    SELECT count(*)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    WHERE orders.order_id IS NULL""").fetchone()[0]
print(f"customers with no order: {n}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
7 Jorge Flores 2025-11-05
13 Rafael Pacheco 2025-10-26
20 Irene Navarro 2025-07-30
customers with no order: 558
~~~
</details>

Jorge Flores, Step 1's customer 7, is the first of them. They are 558, Step 1's difference between the left join and
the inner join: the rows the left join added are exactly the customers with no partner.
<!-- #endregion -->

### Your part: products never sold, and their count

**(a)** The products never sold, with `product_id`, `name` and `added_on`, by `product_id`.

```python
# rows = con.sql("""
#     SELECT products.product_id, products.name, products.added_on
#     FROM products
#     LEFT JOIN order_items ON ____
#     WHERE ____
#     ORDER BY products.product_id""").fetchall()
# for product_id, name, added_on in rows:
#     print(product_id, name, added_on)
```

**(b)** Each product's number of lines, zero included: the six products with the fewest, ties by `product_id`. Count
the lines with `count(order_items.order_id)`, and print `count(*)` beside it. Predict, in a text cell, what
`count(*)` prints for the products of (a).

```python
# rows = con.sql("""
#     SELECT products.product_id, count(order_items.order_id), count(*)
#     FROM products
#     LEFT JOIN order_items ON products.product_id = order_items.product_id
#     GROUP BY ____
#     ORDER BY ____, products.product_id
#     LIMIT 6""").fetchall()
# print("count(order_items.order_id):")
# for product_id, lines, star in rows:
#     print(" ", product_id, lines)
# print("count(*):")
# for product_id, lines, star in rows:
#     print(" ", product_id, star)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
rows = con.sql("""
    SELECT products.product_id, products.name, products.added_on
    FROM products
    LEFT JOIN order_items ON products.product_id = order_items.product_id
    WHERE order_items.order_id IS NULL
    ORDER BY products.product_id""").fetchall()
for product_id, name, added_on in rows:
    print(product_id, name, added_on)

rows = con.sql("""
    SELECT products.product_id, count(order_items.order_id), count(*)
    FROM products
    LEFT JOIN order_items ON products.product_id = order_items.product_id
    GROUP BY products.product_id
    ORDER BY count(order_items.order_id), products.product_id
    LIMIT 6""").fetchall()
print("count(order_items.order_id):")
for product_id, lines, star in rows:
    print(" ", product_id, lines)
print("count(*):")
for product_id, lines, star in rows:
    print(" ", product_id, star)
~~~

~~~text
44 Expanding file, premium 2025-12-12
61 Watercolor set 2025-12-03
101 USB-C cable 2025-12-14
104 HDMI cable, premium 2025-12-18
count(order_items.order_id):
  44 0
  61 0
  101 0
  104 0
  98 112
  38 114
count(*):
  44 1
  61 1
  101 1
  104 1
  98 112
  38 114
~~~
</details>

**(a)** Four products were never sold: Step 1's 4. All four were added in December 2025. **(b)** The four have 0
lines, then product 98 with 112 and product 38 with 114. `count(order_items.order_id)` counts the rows with a value
in that column, so a product with no partner counts 0. `count(*)` counts rows, and the left join kept each of the
four in one row, so it prints 1 for a product that was never sold. For products 98 and 38, which have lines, the two
counts agree.
<!-- #endregion -->

## Step 3: ON or WHERE

The cell asks for the customers with their orders of 2025, twice: once with the year in `ON`, once in `WHERE`. Then
`+` adds a `WHERE` to the first text, to count the customers with no order in 2025.

```python
YEAR_IN_ON = """
    SELECT count(*)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
                    AND orders.ordered_on >= '2025-01-01'
                    AND orders.ordered_on < '2026-01-01'"""
YEAR_IN_WHERE = """
    SELECT count(*)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    WHERE orders.ordered_on >= '2025-01-01'
      AND orders.ordered_on < '2026-01-01'"""
print(f"the year in ON:    {con.sql(YEAR_IN_ON).fetchone()[0]:6,} rows")
print(f"the year in WHERE: {con.sql(YEAR_IN_WHERE).fetchone()[0]:6,} rows")

no_order = con.sql(YEAR_IN_ON + """
    WHERE orders.order_id IS NULL""").fetchone()[0]
print(f"customers with no order in 2025: {no_order}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
the year in ON:    10,122 rows
the year in WHERE:  9,394 rows
customers with no order in 2025: 728
~~~
</details>

In `ON`, the year decides which orders are a customer's partners, and the left join still keeps every customer: the
728 customers with no order in 2025 are kept, one row each. In `WHERE`, the filter runs after the join, on its rows,
and every row of those 728 customers fails it, for one of two reasons. A customer who never ordered, one of Step 1's
558, has one row with `NULL` in `ordered_on`, and a comparison with `NULL` is not true. A customer who ordered only in
other years has rows with those dates, which fail the test. Their rows go, and 9,394 remain, the 2025 orders of
registered customers, as an inner join would give. The difference, 10,122 - 9,394 = 728, is those customers.
<!-- #endregion -->

### Your part: a condition on the kept table

**(a)** Of the customers with no order in 2025, how many joined before 2025 (`customers.joined_on < '2025-01-01'`)?
Add the condition to `YEAR_IN_ON` with `+`. Where does it go, `ON` or `WHERE`? Say why in a text cell.

```python
# n = con.sql(YEAR_IN_ON + """
#     WHERE orders.order_id IS NULL
#       AND ____""").fetchone()[0]
# print(f"no order in 2025, joined before 2025: {n}")
```

**(b)** A colleague lists Humacao's customers with their orders:

~~~text
customers LEFT JOIN orders ON customers.customer_id = orders.customer_id
                          AND customers.town = 'Humacao'
~~~

Predict its rows, its `count(orders.order_id)` and its customers (`count(DISTINCT customers.customer_id)`), then
count them. Why? Fix it, and count again.

```python
# counts = con.sql("""
#     SELECT count(*), count(orders.order_id), count(DISTINCT customers.customer_id)
#     FROM customers
#     LEFT JOIN orders ON customers.customer_id = orders.customer_id
#                     AND customers.town = 'Humacao'""").fetchone()
# print(f"town in ON:    rows {counts[0]}, orders {counts[1]}, customers {counts[2]}")
# counts = con.sql("""
#     SELECT count(*), count(orders.order_id), count(DISTINCT customers.customer_id)
#     FROM customers
#     LEFT JOIN orders ON ____
#     WHERE ____""").fetchone()
# print(f"town in WHERE: rows {counts[0]}, orders {counts[1]}, customers {counts[2]}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
n = con.sql(YEAR_IN_ON + """
    WHERE orders.order_id IS NULL
      AND customers.joined_on < '2025-01-01'""").fetchone()[0]
print(f"no order in 2025, joined before 2025: {n}")

counts = con.sql("""
    SELECT count(*), count(orders.order_id), count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
                    AND customers.town = 'Humacao'""").fetchone()
print(f"town in ON:    rows {counts[0]}, orders {counts[1]}, customers {counts[2]}")
counts = con.sql("""
    SELECT count(*), count(orders.order_id), count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    WHERE customers.town = 'Humacao'""").fetchone()
print(f"town in WHERE: rows {counts[0]}, orders {counts[1]}, customers {counts[2]}")
~~~

~~~text
no order in 2025, joined before 2025: 433
town in ON:    rows 3628, orders 703, customers 3000
town in WHERE: rows 720, orders 703, customers 92
~~~
</details>

**(a)** 433, with the condition in `WHERE`. `joined_on` is a column of `customers`, the kept table: in `ON` it would
only decide which customers may have partners, and the left join would still keep every customer. In `WHERE` it
removes rows. **(b)** In `ON`, `customers.town = 'Humacao'` kept all 3,000 customers: Humacao's have their 703
orders as partners, and every other customer is one row with `NULL` orders, 720 + 2,908 = 3,628 rows. The fix moves
the condition to `WHERE`: 720 rows, the same 703 orders, 92 customers. The 17 rows without an order are Humacao's
customers who never ordered, kept by the left join.
<!-- #endregion -->

## Step 4: Outer joins in a chain

A chain of joins runs one join at a time, as in Lesson 6: each join takes the rows built so far. The cell adds
`order_items` after `customers LEFT JOIN orders`, once with `JOIN` and once with `LEFT JOIN`, then sums two
customers' revenue. `coalesce(x, 0)` gives its first value that is not `NULL`: `x`, or 0 when `x` is `NULL`.

```python
lost = con.sql("""
    SELECT count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    JOIN order_items ON orders.order_id = order_items.order_id""").fetchone()[0]
kept = con.sql("""
    SELECT count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    LEFT JOIN order_items ON orders.order_id = order_items.order_id""").fetchone()[0]
print(f"customers, then JOIN order_items:      {lost:5,}")
print(f"customers, then LEFT JOIN order_items: {kept:5,}")

revenue = con.sql("""
    SELECT customers.customer_id,
           round(sum(order_items.quantity * order_items.price_paid), 2),
           coalesce(round(sum(order_items.quantity * order_items.price_paid), 2), 0)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    LEFT JOIN order_items ON orders.order_id = order_items.order_id
    WHERE customers.customer_id IN (2, 7)
    GROUP BY customers.customer_id
    ORDER BY customers.customer_id""").fetchall()
for customer_id, total, or_zero in revenue:
    print(customer_id, total, or_zero)              # sum, then coalesce(sum, 0)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
customers, then JOIN order_items:      2,442
customers, then LEFT JOIN order_items: 3,000
2 82.01 82.01
7 None 0.0
~~~
</details>

The left join of `orders` kept all 3,000 customers, but the `JOIN` after it lost 558 of them: a customer with no order
has `NULL` in `orders.order_id`, which equals no line's `order_id`, so the inner join drops that row. With `LEFT JOIN`
at both places the 3,000 stay. Customer 2's revenue is 82.01 either way. Customer 7 has no line: the sum of no
value is `NULL`, printed `None`, and `coalesce` turns it into 0.
<!-- #endregion -->

### Your part: the year in a chain

**(a)** Each customer's revenue of 2025, zero included. Where does the year go? Count the customers listed and those
with 0, then the customers listed when the year goes in `WHERE`. Predict the three numbers first.

```python
# n = con.sql("""
#     SELECT count(DISTINCT customers.customer_id)
#     FROM customers
#     LEFT JOIN orders ON customers.customer_id = orders.customer_id
#                     AND ____
#     LEFT JOIN order_items ON orders.order_id = order_items.order_id""").fetchone()[0]
# print(f"listed, the year in ON:    {n:5,}")
# n = ____    # the same chain, the customers with no line
# print(f"of them, with 0:           {n:5,}")
# n = ____    # the year in WHERE
# print(f"listed, the year in WHERE: {n:5,}")
```

**(b)** The chain with `JOIN order_items` lost 558 customers, exactly Step 1's difference. Why no other customer?
Check it in one count: the orders with no line,
`orders LEFT JOIN order_items ON orders.order_id = order_items.order_id WHERE order_items.order_id IS NULL`.

```python
# n = con.sql("""
#     SELECT count(*)
#     FROM orders
#     ____""").fetchone()[0]
# print(f"orders with no line: {n}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
n = con.sql("""
    SELECT count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
                    AND orders.ordered_on >= '2025-01-01'
                    AND orders.ordered_on < '2026-01-01'
    LEFT JOIN order_items ON orders.order_id = order_items.order_id""").fetchone()[0]
print(f"listed, the year in ON:    {n:5,}")
n = con.sql("""
    SELECT count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
                    AND orders.ordered_on >= '2025-01-01'
                    AND orders.ordered_on < '2026-01-01'
    LEFT JOIN order_items ON orders.order_id = order_items.order_id
    WHERE order_items.order_id IS NULL""").fetchone()[0]
print(f"of them, with 0:           {n:5,}")
n = con.sql("""
    SELECT count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    LEFT JOIN order_items ON orders.order_id = order_items.order_id
    WHERE orders.ordered_on >= '2025-01-01'
      AND orders.ordered_on < '2026-01-01'""").fetchone()[0]
print(f"listed, the year in WHERE: {n:5,}")

n = con.sql("""
    SELECT count(*)
    FROM orders
    LEFT JOIN order_items ON orders.order_id = order_items.order_id
    WHERE order_items.order_id IS NULL""").fetchone()[0]
print(f"orders with no line: {n}")
~~~

~~~text
listed, the year in ON:    3,000
of them, with 0:             728
listed, the year in WHERE: 2,272
orders with no line: 0
~~~
</details>

**(a)** The year goes in the `ON` of `orders`: all 3,000 customers are listed, 728 of them with 0, Step 3's customers
with no order in 2025. With the year in `WHERE`, the rows of those 728 fail it, as in Step 3: `NULL` in `ordered_on`
for a customer who never ordered, another year's date for the others. 2,272 customers are listed: the zeros are gone. **(b)** 0 orders have no line, so every order has a partner in
`order_items`. The only rows that fail `JOIN order_items` are the ones with `NULL` in `orders.order_id`: the customers
with no order.
<!-- #endregion -->

## Step 5: One table twice

An alias, `AS name`, gives a table another name for one query, and its columns are then read through that name. Here
`orders` is read twice: as `o24`, the orders of 2024, and as `o25`, the orders of 2025. The customers who ordered in
2024 and not in 2025 are those whose `o25` has no partner. The cell counts their rows and the customers.

```python
counts = con.sql("""
    SELECT count(*), count(DISTINCT customers.customer_id)
    FROM customers
    JOIN orders AS o24 ON customers.customer_id = o24.customer_id
                      AND o24.ordered_on >= '2024-01-01'
                      AND o24.ordered_on < '2025-01-01'
    LEFT JOIN orders AS o25 ON customers.customer_id = o25.customer_id
                           AND o25.ordered_on >= '2025-01-01'
                           AND o25.ordered_on < '2026-01-01'
    WHERE o25.order_id IS NULL""").fetchone()
print(f"ordered in 2024, not in 2025: rows {counts[0]}, customers {counts[1]}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
ordered in 2024, not in 2025: rows 351, customers 155
~~~
</details>

155 customers ordered in 2024 and never in 2025. Each year's condition sits in its own join's `ON`: in `WHERE`, the
2025 condition would remove every row that `o25.order_id IS NULL` keeps.
<!-- #endregion -->

### Your part: the reverse

**(a)** In a text cell: why are there more rows than customers?

**(b)** The reverse: the customers who ordered in 2025 and not in 2024, rows and customers. Of them, how many joined
in 2025 (`customers.joined_on >= '2025-01-01'`)? Predict first.

```python
# counts = con.sql("""
#     SELECT count(*), count(DISTINCT customers.customer_id)
#     FROM customers
#     JOIN orders AS o25 ON ____
#     LEFT JOIN orders AS o24 ON ____
#     WHERE ____""").fetchone()
# print(f"ordered in 2025, not in 2024: rows {counts[0]}, customers {counts[1]}")
# n = ____    # the same customers, joined in 2025
# print(f"of them, joined in 2025: {n}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
counts = con.sql("""
    SELECT count(*), count(DISTINCT customers.customer_id)
    FROM customers
    JOIN orders AS o25 ON customers.customer_id = o25.customer_id
                      AND o25.ordered_on >= '2025-01-01'
                      AND o25.ordered_on < '2026-01-01'
    LEFT JOIN orders AS o24 ON customers.customer_id = o24.customer_id
                           AND o24.ordered_on >= '2024-01-01'
                           AND o24.ordered_on < '2025-01-01'
    WHERE o24.order_id IS NULL""").fetchone()
print(f"ordered in 2025, not in 2024: rows {counts[0]}, customers {counts[1]}")
n = con.sql("""
    SELECT count(DISTINCT customers.customer_id)
    FROM customers
    JOIN orders AS o25 ON customers.customer_id = o25.customer_id
                      AND o25.ordered_on >= '2025-01-01'
                      AND o25.ordered_on < '2026-01-01'
    LEFT JOIN orders AS o24 ON customers.customer_id = o24.customer_id
                           AND o24.ordered_on >= '2024-01-01'
                           AND o24.ordered_on < '2025-01-01'
    WHERE o24.order_id IS NULL
      AND customers.joined_on >= '2025-01-01'""").fetchone()[0]
print(f"of them, joined in 2025: {n}")
~~~

~~~text
ordered in 2025, not in 2024: rows 2247, customers 760
of them, joined in 2025: 522
~~~
</details>

**(a)** The join with `o24` gives one row per 2024 order: a customer with several 2024 orders is several rows, and
`count(*)` counts each of them. `count(DISTINCT customers.customer_id)` counts each customer once. **(b)** 2,247 rows,
760 customers; 522 of them joined in 2025.
<!-- #endregion -->

## Your Turn

### Exercise 1: Kept, lost and gained

**(a)** Make `buyers_2024` and `buyers_2025`, the distinct `customer_id`s that ordered in each year, guests left out,
with `CREATE TABLE ... AS SELECT DISTINCT`.

**(b)** Join the two in one full join. Count its rows, and how many customers were kept (a buyer in both years), lost
(2024 only) and gained (2025 only). Check lost against Step 5.

**(c)** A manager asks for "the share of last year's buyers we kept". In a text cell: which number over which?

**(d)** A campaign calls a gained customer "won back" when they ordered in some year before 2024. Make
`buyers_before`, the distinct `customer_id`s with an order before 2024-01-01. How many of the gained are won back? Of
the rest, how many joined in 2025: does it match Step 5 (b)? Which gained customers should the campaign not call "won
back", and why?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
con.sql("""
    CREATE TABLE buyers_2024 AS
    SELECT DISTINCT customer_id FROM orders
    WHERE ordered_on >= '2024-01-01' AND ordered_on < '2025-01-01'
      AND customer_id IS NOT NULL""")
con.sql("""
    CREATE TABLE buyers_2025 AS
    SELECT DISTINCT customer_id FROM orders
    WHERE ordered_on >= '2025-01-01' AND ordered_on < '2026-01-01'
      AND customer_id IS NOT NULL""")
con.sql("""
    CREATE TABLE buyers_before AS
    SELECT DISTINCT customer_id FROM orders
    WHERE ordered_on < '2024-01-01'
      AND customer_id IS NOT NULL""")
n = con.sql("SELECT count(*) FROM buyers_2024").fetchone()[0]
print(f"buyers 2024: {n:5,}")
n = con.sql("SELECT count(*) FROM buyers_2025").fetchone()[0]
print(f"buyers 2025: {n:5,}")

counts = con.sql("""
    SELECT count(*),
           count(buyers_2024.customer_id),
           count(buyers_2025.customer_id)
    FROM buyers_2024
    FULL JOIN buyers_2025 ON buyers_2024.customer_id = buyers_2025.customer_id""").fetchone()
print(f"full join:   {counts[0]:5,} rows")
print(f"kept:        {counts[1] + counts[2] - counts[0]:5,}")
print(f"lost:        {counts[0] - counts[2]:5,}")
print(f"gained:      {counts[0] - counts[1]:5,}")
print(f"kept over 2024's buyers: {100 * (counts[1] + counts[2] - counts[0]) / counts[1]:.1f}%")

GAINED = """
    SELECT count(*)
    FROM buyers_2025
    LEFT JOIN buyers_2024 ON buyers_2025.customer_id = buyers_2024.customer_id
    LEFT JOIN buyers_before ON buyers_2025.customer_id = buyers_before.customer_id
    JOIN customers ON buyers_2025.customer_id = customers.customer_id
    WHERE buyers_2024.customer_id IS NULL"""
n = con.sql(GAINED + """
      AND buyers_before.customer_id IS NOT NULL""").fetchone()[0]
print(f"gained, won back:                      {n:4}")
n = con.sql(GAINED + """
      AND buyers_before.customer_id IS NULL
      AND customers.joined_on >= '2025-01-01'""").fetchone()[0]
print(f"gained, not won back, joined in 2025:  {n:4}")
n = con.sql(GAINED + """
      AND buyers_before.customer_id IS NULL
      AND customers.joined_on < '2025-01-01'""").fetchone()[0]
print(f"gained, not won back, joined earlier:  {n:4}")
~~~

~~~text
buyers 2024: 1,667
buyers 2025: 2,272
full join:   2,427 rows
kept:        1,512
lost:          155
gained:        760
kept over 2024's buyers: 90.7%
gained, won back:                        31
gained, not won back, joined in 2025:   522
gained, not won back, joined earlier:   207
~~~
</details>

**(a), (b)** 1,667 customers bought in 2024 and 2,272 in 2025. The full join has 2,427 rows, one for each customer
who bought in either year. `count(buyers_2024.customer_id)` counts the rows with a 2024 buyer, kept or lost, and
`count(buyers_2025.customer_id)` the rows with a 2025 buyer, kept or gained. So kept is 1,667 + 2,272 - 2,427 = 1,512,
lost is 2,427 - 2,272 = 155 and gained is 2,427 - 1,667 = 760. The lost are the same 155 customers as Step 5.
**(c)** 1,512 kept over the 1,667 buyers of 2024: 90.7%. The share is of last year's buyers, so it is not taken
over the full join's 2,427 rows (62.3%) or 2025's 2,272 buyers (66.5%), which count customers who were never last
year's. **(d)** The 760 gained split into won back, joined in 2025 and joined earlier: 31, 522 and 207. The 522 are the
same 522 as Step 5 (b). Only the 31 are won back. The other 729 had no order before 2025, so they were never lost:
the 522 are new customers, and the 207 had an account before 2025 but ordered for the first time in 2025. The
campaign should call neither group "won back".

<!-- #endregion -->

### Exercise 2: December, product by product

The buyer wants each product's revenue of December 2025, every product listed. A colleague writes:

~~~text
products LEFT JOIN order_items ON products.product_id = order_items.product_id
         LEFT JOIN orders ON orders.order_id = order_items.order_id
                         AND orders.ordered_on >= '2025-12-01'
                         AND orders.ordered_on < '2026-01-01'
~~~

**(a)** Run it as one totals row: `count(DISTINCT products.product_id)`, `count(order_items.order_id)`,
`count(orders.order_id)` and the revenue. What is wrong?

**(b)** Make `december`, December's lines
(`CREATE TABLE december AS SELECT order_items.* FROM order_items JOIN orders ...`), then count the same totals on
`products LEFT JOIN december`.

**(c)** Which products show 0? List them with their December revenue, as `round(sum(...), 2)` and as
`coalesce(..., 0)`. Should the list of slow sellers to drop include them? Say why in a text cell.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
counts = con.sql("""
    SELECT count(DISTINCT products.product_id),
           count(order_items.order_id),
           count(orders.order_id),
           round(sum(order_items.quantity * order_items.price_paid), 2)
    FROM products
    LEFT JOIN order_items ON products.product_id = order_items.product_id
    LEFT JOIN orders ON orders.order_id = order_items.order_id
                    AND orders.ordered_on >= '2025-12-01'
                    AND orders.ordered_on < '2026-01-01'""").fetchone()
print("the colleague's query:")
print(f"  products {counts[0]}, lines {counts[1]}, orders {counts[2]}, revenue {counts[3]:.2f}")
span = con.sql("SELECT min(ordered_on), max(ordered_on) FROM orders").fetchone()
print(f"  the shop's orders run from {span[0]} to {span[1]}")

con.sql("""
    CREATE TABLE december AS
    SELECT order_items.*
    FROM order_items
    JOIN orders ON orders.order_id = order_items.order_id
    WHERE orders.ordered_on >= '2025-12-01'
      AND orders.ordered_on < '2026-01-01'""")
n = con.sql("SELECT count(*) FROM december").fetchone()[0]
print(f"lines in december: {n}")
counts = con.sql("""
    SELECT count(DISTINCT products.product_id),
           count(december.order_id),
           round(sum(december.quantity * december.price_paid), 2)
    FROM products
    LEFT JOIN december ON products.product_id = december.product_id""").fetchone()
print("products LEFT JOIN december:")
print(f"  products {counts[0]}, lines {counts[1]}, revenue {counts[2]:.2f}")

rows = con.sql("""
    SELECT products.product_id, products.added_on,
           round(sum(december.quantity * december.price_paid), 2),
           coalesce(round(sum(december.quantity * december.price_paid), 2), 0)
    FROM products
    LEFT JOIN december ON products.product_id = december.product_id
    WHERE december.order_id IS NULL
    GROUP BY products.product_id, products.added_on
    ORDER BY products.product_id""").fetchall()
print("no line in December (product, added on, sum, coalesce(sum, 0)):")
for product_id, added_on, total, or_zero in rows:
    print(" ", product_id, added_on, total, or_zero)
~~~

~~~text
the colleague's query:
  products 120, lines 55846, orders 2587, revenue 1783963.40
  the shop's orders run from 2023-01-01 to 2025-12-31
lines in december: 2587
products LEFT JOIN december:
  products 120, lines 2587, revenue 83848.44
no line in December (product, added on, sum, coalesce(sum, 0)):
  44 2025-12-12 None 0.0
  61 2025-12-03 None 0.0
  101 2025-12-14 None 0.0
  104 2025-12-18 None 0.0
~~~
</details>

**(a)** The December condition sits in the `ON` of `orders`, the last join: it only decides which lines get an order
as a partner. `products LEFT JOIN order_items` had already kept every line, so the query counted
every line of the shop's three years, from 2023-01-01 to 2025-12-31, and summed all of them: 55,846 lines and
1,783,963.40 of revenue. Only `count(orders.order_id)` counts December's lines, 2,587. **(b)** `december` holds those
2,587 lines. `products LEFT JOIN december` lists the 120 products with the same 2,587 lines and 83,848.44 of revenue,
December's. **(c)** Four products show 0: the four products never sold of Step 2, added between 2025-12-03 and
2025-12-18. Each is one row with `NULL` in every column of `december`, so its `sum` is `NULL`, printed `None`; the 0
comes from `coalesce`. They have been on sale only since then, so their 0 says nothing yet about how they sell. Leave them out of
the list of slow sellers to drop, and say so beside the list.
<!-- #endregion -->

## Summary

- An inner join keeps the pairs. A **left join** keeps every row of its kept table, a right join every row of the
  other, a full join both: on the shop, 23,926 pairs, 24,484 rows with the 558 customers who never ordered, 25,500
  with the 1,574 guests' orders, 26,058 with both.
- The rows with no partner are the outer join's rows with `NULL` in the other table's key: `IS NULL` on that key
  found the 558 customers who never ordered and the four products never sold.
- `count(b.column)` counts the rows with a value in that column, so a row with no partner counts 0; `count(*)`
  counted it 1. `coalesce(x, 0)` turned a `NULL` sum into 0.
- A condition on the other table's columns in `ON` chooses partners and keeps every row; in `WHERE` it removes the
  rows with no partner: 10,122 rows against 9,394 for the year 2025. A condition on the kept table's columns belongs
  in `WHERE`.
- In a chain, an inner join after an outer one dropped the 558 customers again; `LEFT JOIN` at each place kept them.
- An alias reads one table twice, `orders AS o24` and `orders AS o25`: 155 customers bought in 2024 and not in 2025,
  760 in 2025 and not in 2024.
- Choose the join from the rows the answer must keep: the zeros of December, the buyers of two years. Lesson 12 takes
  up `count`, `sum` and `avg` over groups.

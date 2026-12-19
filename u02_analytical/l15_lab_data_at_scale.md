---
title: "Lab: Data at Scale: Generating and Loading Ten Million Rows"
unit: "II"
lesson: 15
type: lab
tags: [generated data, scale factor, CROSS JOIN, range, resampling, seed, NumPy, loading, INSERT, Parquet, row groups, duckdb]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Data at Scale: Generating and Loading Ten Million Rows

**Goal:** make Lesson 6's shop 180 times larger, check what the copies keep, load rows a row at a time and in one
statement, pick whole orders with a seed, see what a generator that draws each column apart breaks, and write the
copies to Parquet in the order Lesson 16's questions need. This lab goes with the concept page
[Data at Scale: Generating and Loading Ten Million Rows](l15_concept_data_at_scale.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 copies the shop 180 times with new keys and checks the copies, Step 2 loads the same rows a row at a time and in one statement, Step 3 picks whole orders with a seed, Step 4 draws each column apart, Step 5 writes the files for Lesson 16, and the two exercises of *Your Turn* judge which keys to renumber and a colleague's copies. In class: the Setup and Steps 1 and 2; afterwards: Steps 3, 4 and 5 and the two exercises of *Your Turn*. Each Step runs given cells; then you predict, in a text cell, what your own cell will print, and run it. A cell that creates a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u02_analytical/l15_lab_data_at_scale.ipynb)

## Setup

As in Lessons 9 to 14, the SQL runs from Python: `con.sql(...)` sends a query to DuckDB, and the program keeps using its
result. The cell below is Lesson 12's Setup, unchanged: it loads the six tables of Lesson 6's shop into a DuckDB
database in memory, each column's type guessed from the file, and declares no key. Nothing to install: Colab has DuckDB,
NumPy, pandas and requests.

```python
from pathlib import Path

import duckdb
import requests

FOLDER = Path("../u01_relational/data/shop")        # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/shop"     # on Colab: the course's site
con = duckdb.connect()                              # a database in memory
for name in ["towns", "customers", "categories",
             "products", "orders", "order_items"]:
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

The six tables, as schema lines, as Lesson 12 printed them:

~~~text
towns(town PK, region FK -> regions)
categories(category PK, department FK -> departments)
customers(customer_id PK, name, town FK -> towns, joined_on)
products(product_id PK, name, category FK -> categories, price, added_on)
orders(order_id PK, customer_id FK -> customers, ordered_on)
order_items(order_id PK FK -> orders, line PK,
  product_id FK -> products, quantity, price_paid)
~~~

The keys in these lines are the shop's rules; the tables loaded above declare none, so nothing but our own checks will
catch a broken one. A guest's order has `NULL` in `customer_id`: no customer stands behind it.

One more fact this lab uses: the order ids grow with the dates. The query below puts beside each order the date of the
order with the previous id (`lag`, Lesson 14) and counts the orders dated before it.
<!-- #endregion -->

```python
n = con.sql("""
    SELECT count(*) AS dated_before
    FROM (SELECT ordered_on,
                 lag(ordered_on) OVER (ORDER BY order_id) AS previous
          FROM orders)
    WHERE ordered_on < previous""").fetchone()[0]
print(f"orders dated before the previous id: {n}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
orders dated before the previous id: 0
~~~
</details>

No order is dated before the order with the previous id: in `order_id`'s order, the dates never go back. Step 5 uses this.
Lesson 16 needs ten million lines of orders to time its queries on, and the shop has 55,846. This lab makes them, checks
them and writes them.
<!-- #endregion -->

## Step 1: Ten million lines by copying

The first generator copies the shop `K = 180` times. `CROSS JOIN range(1, {K} + 1) AS c(i)` pairs each row with each
number `i` from 1 to 180, so each row comes out 180 times, once for each copy. Each copy needs new keys:
`(o.order_id - 1) * {K} + c.i` gives order $j$'s copy $i$ the id $(j - 1)\,k + i$, so each order's 180 copies sit together.
The lines take the same formula on their `order_id`, so each line points to its own copy of its order, and the customers
are renumbered too, each copy with its own customers. A guest's `NULL` stays `NULL`: `(NULL - 1) * 180 + i` is `NULL`.

**(a) Predict first,** in a text cell, before you run the cell below: how many rows will each of the three tables have?
Use the Setup's counts.

```python
K = 180                                             # the scale factor
con.sql(f"""
    CREATE TABLE customers_x AS
    SELECT (cu.customer_id - 1) * {K} + c.i AS customer_id,
           cu.name, cu.town, cu.joined_on
    FROM customers AS cu CROSS JOIN range(1, {K} + 1) AS c(i)""")
con.sql(f"""
    CREATE TABLE orders_x AS
    SELECT (o.order_id - 1) * {K} + c.i AS order_id,
           (o.customer_id - 1) * {K} + c.i AS customer_id,
           o.ordered_on
    FROM orders AS o CROSS JOIN range(1, {K} + 1) AS c(i)""")
con.sql(f"""
    CREATE TABLE items_x AS
    SELECT (it.order_id - 1) * {K} + c.i AS order_id,
           it.line, it.product_id, it.quantity,
           CAST(it.price_paid AS DECIMAL(8, 2)) AS price_paid
    FROM order_items AS it CROSS JOIN range(1, {K} + 1) AS c(i)""")
for name in ["customers_x", "orders_x", "items_x"]:
    n = con.sql(f"SELECT count(*) FROM {name}").fetchone()[0]
    print(f"{name:12} {n:10,} rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
customers_x     540,000 rows
orders_x      4,590,000 rows
items_x      10,052,280 rows
~~~
</details>

Each count is the Setup's times 180: 3,000 customers, 25,500 orders and 55,846 lines became 540,000, 4,590,000 and
10,052,280 rows. Three statements made ten million lines, with no loop in Python. The cast of `price_paid` to
`DECIMAL(8, 2)` keeps the money exact: the CSV's prices were read as `DOUBLE`.

A count says nothing about the keys or the links. The cell below checks what this generator promises: as many different
`order_id` as orders, no line with no order, no order with no line (every real order has one), and a revenue 180 times
the real one.
<!-- #endregion -->

```python
CHECKS = {
    "orders": "SELECT count(*) FROM orders_x",
    "different order_id": "SELECT count(DISTINCT order_id) FROM orders_x",
    "lines with no order": """
        SELECT count(*) FROM items_x AS it
        LEFT JOIN orders_x AS o ON o.order_id = it.order_id
        WHERE o.order_id IS NULL""",
    "orders with no line": """
        SELECT count(*) FROM orders_x AS o
        LEFT JOIN items_x AS it ON it.order_id = o.order_id
        WHERE it.order_id IS NULL""",
    "revenue, copies": """
        SELECT sum(quantity * price_paid) FROM items_x""",
    "revenue, real": """
        SELECT sum(quantity * CAST(price_paid AS DECIMAL(8, 2)))
        FROM order_items""",
}
for what, sql in CHECKS.items():
    print(f"{what:20} {con.sql(sql).fetchone()[0]:>16,}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
orders                      4,590,000
different order_id          4,590,000
lines with no order                 0
orders with no line                 0
revenue, copies        321,113,412.00
revenue, real            1,783,963.40
~~~
</details>

Every check passes. `order_id` has as many different values as `orders_x` has rows, so it is a key (Lesson 2); the two
`LEFT JOIN`s (Lesson 11) find no line without its order and no order without a line; and 321,113,412.00 is 180 times
1,783,963.40, to the cent, because each line's `quantity` and `price_paid` are copied unchanged. A check passed says only
that this check finds nothing wrong: Exercise 2 below shows a mistake that one of these checks catches and the others do
not.
<!-- #endregion -->

### Your part: the key of the lines, the customers, and where a copy comes from

**(b)** The lines' key is the pair (`order_id`, `line`). Count the rows of `items_x` and its different pairs. Predict
first: equal or not?

```python
# rows = con.sql("SELECT count(*) FROM items_x").fetchone()[0]
# pairs = con.sql("""
#     SELECT count(*)
#     FROM (SELECT DISTINCT ____ FROM items_x)""").fetchone()[0]
# print(f"rows {rows:,}  different (order_id, line) {pairs:,}")
```

**(c)** For the real shop and for the copies: the revenue an order, the different `customer_id`, and the guests' orders.
Predict first: which of the three are 180 times the real one, and which are the same?

```python
# for name, orders, items in [("real", "orders", "order_items"),
#                             ("copies", "orders_x", "items_x")]:
#     n, customers, guests = con.sql(f"""
#         SELECT count(*), count(DISTINCT ____),
#                count(*) - count(customer_id)
#         FROM {orders}""").fetchone()
#     revenue = con.sql(f"""
#         SELECT sum(quantity * CAST(price_paid AS DECIMAL(8, 2)))
#         FROM {items}""").fetchone()[0]
#     print(f"{name:7} revenue an order {____:6.2f}  "
#           f"customers {customers:>8,}  guests' orders {guests:>8,}")
```

**(d)** By hand: the ids of order 2's copies, from and to; and the real order $j$ and the copy $i$ of `orders_x`'s order
4,000,000. Then check $j$ and $i$ with the formula. **Hint:** $4{,}000{,}000 - 1 = 3{,}999{,}999$; divide it by 180.

```python
# j, i = ____, ____
# print(f"order {j:,}, copy {i}: order_id {(j - 1) * K + i:,}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
rows = con.sql("SELECT count(*) FROM items_x").fetchone()[0]
pairs = con.sql("""
    SELECT count(*)
    FROM (SELECT DISTINCT order_id, line FROM items_x)""").fetchone()[0]
print(f"rows {rows:,}  different (order_id, line) {pairs:,}")
~~~

~~~text
rows 10,052,280  different (order_id, line) 10,052,280
~~~

~~~python
for name, orders, items in [("real", "orders", "order_items"),
                            ("copies", "orders_x", "items_x")]:
    n, customers, guests = con.sql(f"""
        SELECT count(*), count(DISTINCT customer_id),
               count(*) - count(customer_id)
        FROM {orders}""").fetchone()
    revenue = con.sql(f"""
        SELECT sum(quantity * CAST(price_paid AS DECIMAL(8, 2)))
        FROM {items}""").fetchone()[0]
    print(f"{name:7} revenue an order {revenue / n:6.2f}  "
          f"customers {customers:>8,}  guests' orders {guests:>8,}")
~~~

~~~text
real    revenue an order  69.96  customers    2,442  guests' orders    1,574
copies  revenue an order  69.96  customers  439,560  guests' orders  283,320
~~~

~~~python
j, i = 22_223, 40
print(f"order {j:,}, copy {i}: order_id {(j - 1) * K + i:,}")
~~~

~~~text
order 22,223, copy 40: order_id 4,000,000
~~~

**(b)** Equal, 10,052,280 each: (`order_id`, `line`) is still a key, because each copy has its own `order_id` and keeps
the real lines' numbers.

**(c)** The revenue an order is 69.96 in both: the revenue and the orders are each 180 times the real ones. The
different `customer_id` go from 2,442 to 439,560, 180 times as many, because each copy has its own customers. The
guests' orders, 283,320, are 180 times 1,574: their `NULL` stays `NULL` in every copy, and `count(DISTINCT customer_id)`
skips it.

**(d)** Order 2's copies are $(2 - 1) \cdot 180 + 1 = 181$ to $2 \cdot 180 = 360$. And $3{,}999{,}999 = 22{,}222 \cdot 180 + 39$,
so order 4,000,000 is the real order 22,223, copy 40.
</details>
<!-- #endregion -->

## Step 2: A row at a time, or one statement

Step 1 made its rows inside DuckDB. Data that come from a program are loaded, and how they are loaded counts. The cell
below loads the same 5,000 rows of `order_items` into an empty table `t` three ways: an `INSERT` for each row, the same
`INSERT` through `executemany`, and one statement, `INSERT INTO t SELECT * FROM sample`, which reads the pandas
DataFrame `sample` whole. Each `?` in `INSERT` takes one value of the row's tuple (Lesson 22 says why this beats pasting
the values into the text). Each way runs three times, each time into a new empty `t`, and keeps its best time (Lesson 9's
`timeit.repeat`); the cell prints verdicts, not seconds, since the seconds change with the machine.

```python
import timeit

sample = con.sql("SELECT * FROM order_items LIMIT 5000").df()
rows = list(sample.itertuples(index=False, name=None))   # tuples
INSERT = "INSERT INTO t VALUES (?, ?, ?, ?, ?)"           # a ? for each value

def empty_table():
    con.execute("CREATE OR REPLACE TABLE t AS "
                "SELECT * FROM order_items LIMIT 0")      # same columns, no row

def a_row_at_a_time():
    for row in rows:
        con.execute(INSERT, row)                          # a statement a row

def with_executemany():
    con.executemany(INSERT, rows)

def in_bulk():
    con.execute("INSERT INTO t SELECT * FROM sample")     # one statement

times, counts = [], []
for load in [a_row_at_a_time, with_executemany, in_bulk]:
    times.append(min(timeit.repeat(load, setup=empty_table, number=1, repeat=3)))
    counts.append(con.sql("SELECT count(*) FROM t").fetchone()[0])
row_s, many_s, bulk_s = times
print(f"rows in t after each way: {counts}")
print(f"a row at a time, over 100 times slower: {row_s > 100 * bulk_s}")
print(f"executemany, over 100 times slower:     {many_s > 100 * bulk_s}")
minutes = row_s / len(rows) * 10_052_280 / 60
print(f"10,052,280 rows a row at a time, over 10 minutes: {minutes > 10}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
rows in t after each way: [5000, 5000, 5000]
a row at a time, over 100 times slower: True
executemany, over 100 times slower:     True
10,052,280 rows a row at a time, over 10 minutes: True
~~~
</details>

All three ways leave the same 5,000 rows in `t`, so the times compare the same work. A row at a time, DuckDB parses and
runs one statement for each row, 5,000 times; `executemany` still runs one `INSERT` for each row. One statement is parsed
and planned once, and each step of it runs once for each vector of 2,048 rows (Lesson 9). On this machine both loops
took over 100 times as long as one statement, and at the loop's rate Step 1's ten million lines would have taken over
ten minutes.

The same holds for drawing numbers. The cell below draws 200,000 picks from 1 to 25,500 with the same seed twice: one
at a time in a Python loop, and at once with NumPy's `size=`, a single call.
<!-- #endregion -->

```python
import numpy as np
import pandas as pd

def in_a_loop():
    rng = np.random.default_rng(15)                       # the seed
    return [int(rng.integers(1, 25_501)) for _ in range(200_000)]

def at_once():
    rng = np.random.default_rng(15)                       # the same seed
    return rng.integers(1, 25_501, size=200_000).tolist()

loop_s = min(timeit.repeat(in_a_loop, number=1, repeat=3))
once_s = min(timeit.repeat(at_once, number=1, repeat=3))
print(f"the same 200,000 picks: {in_a_loop() == at_once()}")
print(f"the loop, over 10 times slower: {loop_s > 10 * once_s}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
the same 200,000 picks: True
the loop, over 10 times slower: True
~~~
</details>

The same seed gave the same 200,000 picks both ways, so the two ways did the same work; the loop, one call for each
pick, took over 10 times as long as the single call. `rng.integers(1, 25_501)` leaves the high end out: the picks run
from 1 to 25,500.
<!-- #endregion -->

### Your part: the controls, the ratios, a table of ten million rows, and what we may say

**(a)** In a text cell: what is the control of each comparison above, and which line of each cell shows that the ways
did the same work?

**(b)** Print the two ratios of the first cell, rounded to a whole number. Predict first: in a text cell, what do they
depend on, besides the way of loading?

```python
# print(f"a row at a time / one statement: {____:.0f}")
# print(f"executemany / one statement:     {many_s / bulk_s:.0f}")
```

**(c)** Copy `items_x` into a new table `t2` with one statement, and count its rows. Predict the count first.

```python
# con.sql("CREATE TABLE t2 AS ____")
# print(f"t2: {con.sql('SELECT count(*) FROM t2').fetchone()[0]:,} rows")
```

**(d)** In a text cell: may we write "PostgreSQL loads a row at a time 100 times slower than in one statement"?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** Each way of loading is the others' control: the same 5,000 rows into the same empty table, counted after each,
`[5000, 5000, 5000]`. For the draws, one seed: `the same 200,000 picks: True`.

**(b)**

~~~python
print(f"a row at a time / one statement: {row_s / bulk_s:.0f}")
print(f"executemany / one statement:     {many_s / bulk_s:.0f}")
~~~

Both ratios are over 100, as the first cell's `True` said; their exact values change from run to run, so none is printed
here. A ratio depends on the machine, on the rows (how many, how wide) and on DuckDB's version.

**(c)**

~~~python
con.sql("CREATE TABLE t2 AS SELECT * FROM items_x")
print(f"t2: {con.sql('SELECT count(*) FROM t2').fetchone()[0]:,} rows")
~~~

~~~text
t2: 10,052,280 rows
~~~

Step 1's count: one statement copies all ten million rows.

**(d)** No. Only DuckDB was measured here, on this machine. A claim about PostgreSQL needs a measurement on PostgreSQL.
</details>
<!-- #endregion -->

## Step 3: Whole orders picked with a seed

The copies repeat each real order exactly 180 times. A second generator resamples: for each of `N` new orders it picks
one of the 25,500 real orders, with a seeded generator and with replacement, and takes the picked order whole, with its
customer, its date and all its lines, by a join on the pick. The new key is the new order's number, 1 to `N`. `profile`
prints, for each shop, its orders, lines, lines per order, percent of guests' orders and revenue an order.

**(a) Predict first,** in a text cell: in which of these figures can the copies differ from the real shop, the counts
taken 180 times? And the resampled orders? After running, note which did.

```python
N = 4_590_000                                       # as many orders as the copies
rng = np.random.default_rng(15)
picks = pd.DataFrame({"order_id": np.arange(1, N + 1),
                      "pick": rng.integers(1, 25_501, size=N)})
con.sql("""
    CREATE TABLE orders_r AS
    SELECT p.order_id, o.customer_id, o.ordered_on
    FROM picks AS p JOIN orders AS o ON o.order_id = p.pick""")
con.sql("""
    CREATE TABLE items_r AS
    SELECT p.order_id, it.line, it.product_id, it.quantity,
           CAST(it.price_paid AS DECIMAL(8, 2)) AS price_paid
    FROM picks AS p JOIN order_items AS it ON it.order_id = p.pick""")

def profile(orders, items):
    n, guests = con.sql(f"""
        SELECT count(*), count(*) - count(customer_id)
        FROM {orders}""").fetchone()
    lines, revenue = con.sql(f"""
        SELECT count(*), sum(quantity * price_paid)
        FROM {items}""").fetchone()
    return n, lines, lines / n, 100 * guests / n, revenue / n

print("              orders       lines  per order  guests  revenue")
for name, orders, items in [("real", "orders", "order_items"),
                            ("copies", "orders_x", "items_x"),
                            ("resampled", "orders_r", "items_r")]:
    n, lines, per, guests, rev = profile(orders, items)
    print(f"{name:10} {n:>10,} {lines:>11,} {per:10.3f} {guests:6.2f}% {rev:8.2f}")
low, high, never = con.sql("""
    SELECT min(times), max(times), 25500 - count(*)
    FROM (SELECT pick, count(*) AS times
          FROM picks GROUP BY pick)""").fetchone()
print(f"each real order picked {low} to {high} times; never: {never}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
              orders       lines  per order  guests  revenue
real           25,500      55,846      2.190   6.17%    69.96
copies      4,590,000  10,052,280      2.190   6.17%    69.96
resampled   4,590,000  10,050,674      2.190   6.17%    69.94
each real order picked 127 to 241 times; never: 0
~~~
</details>

The copies have 180 times the real orders and lines, and the same three averages exactly: each real order is there 180
times. The resampled orders are as many as the copies, but their lines, 10,050,674 against the copies' 10,052,280, and
their revenue an order, 69.94 against 69.96, differ: each real order was picked between 127 and 241 times, not 180
times each. Their lines per order and percent of guests agree with the real ones to the printed digits. What goes
together stayed together: each resampled order has a real order's customer, date and lines.
<!-- #endregion -->

### Your part: the same seed, another seed, and every order picked

**(b)** Draw the `N` picks again, with `default_rng(15)` and then with `default_rng(16)`, and compare each with
`picks["pick"]`. Predict first: which seed gives the same picks?

```python
# for seed in [15, 16]:
#     rng = np.random.default_rng(____)
#     new = rng.integers(1, 25_501, size=N)
#     same = new.tolist() == picks["pick"].tolist()
#     print(f"seed {seed}: the same picks: {same}")
```

**(c)** In a text cell: why was every real order picked here, while in the toy of
[section 3 of the concept page](l15_concept_data_at_scale.qmd#c3-resample) the guest's order was never picked?

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for seed in [15, 16]:
    rng = np.random.default_rng(seed)
    new = rng.integers(1, 25_501, size=N)
    same = new.tolist() == picks["pick"].tolist()
    print(f"seed {seed}: the same picks: {same}")
~~~

~~~text
seed 15: the same picks: True
seed 16: the same picks: False
~~~

The same seed, NumPy version and calls drew the same 4,590,000 picks, so anyone can make `orders_r` again and check a
result on it. Seed 16 drew other picks, and so would make another table.

**(c)** Here 4,590,000 picks fell among 25,500 orders, 180 picks for each order on average, and each real order was
picked 127 to 241 times, none never. The toy drew six picks among four orders, so few that one order could be missed.
[Three more things, on the concept page](l15_concept_data_at_scale.qmd#to-read-later) gives the chance that a row is
never picked.
</details>
<!-- #endregion -->

## Step 4: Each column drawn apart

A colleague proposes a third generator, simpler than joining on picks: draw each column of the lines by itself from the
real column's values, and each line's `order_id` among `orders_x`'s ids, 1 to 4,590,000. The cell below makes the same
number of lines as the copies, into `items_c`, and compares it with the real lines.

```python
M = 10_052_280                                      # as many lines as the copies
real = con.sql("SELECT product_id, quantity, price_paid FROM order_items").df()
rng = np.random.default_rng(15)
apart = pd.DataFrame({                              # each column drawn alone
    "order_id": rng.integers(1, N + 1, size=M),
    "product_id": rng.choice(real["product_id"].to_numpy(), size=M),
    "quantity": rng.choice(real["quantity"].to_numpy(), size=M),
    "price_paid": rng.choice(real["price_paid"].to_numpy(), size=M)})
con.sql("CREATE TABLE items_c AS SELECT * FROM apart")
no_line = con.sql("""
    SELECT count(*) FROM orders_x AS o
    LEFT JOIN items_c AS it ON it.order_id = o.order_id
    WHERE it.order_id IS NULL""").fetchone()[0]
print(f"orders with no line: {no_line:,} of {N:,} ({100 * no_line / N:.1f}%)")
for name, items in [("real", "order_items"), ("columns apart", "items_c")]:
    most = con.sql(f"""
        SELECT max(n) FROM (SELECT order_id, count(*) AS n
                            FROM {items} GROUP BY order_id)""").fetchone()[0]
    q, p, r = con.sql(f"""
        SELECT avg(quantity), avg(price_paid), avg(quantity * price_paid)
        FROM {items}""").fetchone()
    print(f"{name:14} most lines {most:2}  quantity {q:.3f}  "
          f"price {p:5.2f}  revenue a line {r:5.2f}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
orders with no line: 513,184 of 4,590,000 (11.2%)
real           most lines  5  quantity 1.884  price 20.61  revenue a line 31.94
columns apart  most lines 13  quantity 1.884  price 20.61  revenue a line 38.83
~~~
</details>

513,184 of the 4,590,000 orders, 11.2%, got no line, though every real order has one; and one order got 13 lines,
where no real order has more than 5. Each column's average held, 1.884 for the quantity and 20.61 for the price, yet
the revenue a line went from 31.94 to 38.83. The generator kept each column's values and lost what went with what.
<!-- #endregion -->

### Your part: Step 1's checks, the averages, and the missing rule

**(a)** Run Step 1's checks on `items_c` in place of `items_x`, with the revenue rounded to a whole number. Predict
first: which checks fail, and which pass?

```python
# CHECKS_C = {
#     "orders": "SELECT count(*) FROM orders_x",
#     "different order_id": "SELECT count(DISTINCT order_id) FROM orders_x",
#     "lines with no order": """
#         SELECT count(*) FROM ____ AS it
#         LEFT JOIN orders_x AS o ON o.order_id = it.order_id
#         WHERE o.order_id IS NULL""",
#     "orders with no line": """
#         SELECT count(*) FROM orders_x AS o
#         LEFT JOIN ____ AS it ON it.order_id = o.order_id
#         WHERE it.order_id IS NULL""",
#     "revenue, apart": """
#         SELECT CAST(round(sum(quantity * price_paid)) AS BIGINT)
#         FROM ____""",
# }
# for what, sql in CHECKS_C.items():
#     print(f"{what:20} {con.sql(sql).fetchone()[0]:>16,}")
```

**(b)** Why do the averages of `quantity` and `price_paid` hold, and the revenue a line not? Compute, for the real
lines, `avg(quantity) * avg(price_paid)`, and compare it with the cell's two revenues a line.

```python
# q, p = con.sql("""
#     SELECT avg(quantity), avg(price_paid)
#     FROM ____""").fetchone()
# print(f"real: avg(quantity) * avg(price_paid) = {q * p:.2f}")
```

**(c)** In a text cell: name a rule of the shop the generator should have written.

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
CHECKS_C = {
    "orders": "SELECT count(*) FROM orders_x",
    "different order_id": "SELECT count(DISTINCT order_id) FROM orders_x",
    "lines with no order": """
        SELECT count(*) FROM items_c AS it
        LEFT JOIN orders_x AS o ON o.order_id = it.order_id
        WHERE o.order_id IS NULL""",
    "orders with no line": """
        SELECT count(*) FROM orders_x AS o
        LEFT JOIN items_c AS it ON it.order_id = o.order_id
        WHERE it.order_id IS NULL""",
    "revenue, apart": """
        SELECT CAST(round(sum(quantity * price_paid)) AS BIGINT)
        FROM items_c""",
}
for what, sql in CHECKS_C.items():
    print(f"{what:20} {con.sql(sql).fetchone()[0]:>16,}")
~~~

~~~text
orders                      4,590,000
different order_id          4,590,000
lines with no order                 0
orders with no line           513,184
revenue, apart            390,372,761
~~~

**(a)** Two checks fail: orders with no line, 513,184 (the cell's first line), and the revenue, 390,372,761 against the
copies' 321,113,412.00. In `items_c`, `price_paid` is a `DOUBLE`, so the sum's last digits can change with the order in
which DuckDB adds the rows; rounded to a whole number, it stays. Three pass: the count and the different `order_id` read
the same `orders_x` as in Step 1, so they cannot fail here, and say nothing about the lines; and no line lacks its order,
since each `order_id` was drawn among `orders_x`'s.

~~~python
q, p = con.sql("""
    SELECT avg(quantity), avg(price_paid)
    FROM order_items""").fetchone()
print(f"real: avg(quantity) * avg(price_paid) = {q * p:.2f}")
~~~

~~~text
real: avg(quantity) * avg(price_paid) = 38.83
~~~

**(b)** Each column was drawn from the real column's values, so over ten million rows its average came out about the
real one. The revenue a line is the average of `quantity * price_paid`, which depends on which quantity goes with which
price. Drawn apart, a quantity meets any price, and the average of the product comes out about the product of the
averages: 38.83, the cell's figure for `items_c`. The real 31.94 is lower: in the shop, expensive items sell in small
quantities, and cheap ones in larger quantities.

**(c)** At least one line for each order (a rule no constraint states, Lesson 7); or a key for the lines,
(`order_id`, `line`): `items_c` has no `line` at all.
</details>
<!-- #endregion -->

## Step 5: Files in the order a filter needs

Lesson 16 times its queries on files, so the copies are written to Parquet (Lesson 10). The cell below makes the folder
`/tmp/shop_x/` and writes each `_x` table to it, sorted by its key: `ORDER BY` when writing fixes the order of the
file's rows, which a query without `ORDER BY` does not promise. Then it counts each file's rows back from the file.

```python
Path("/tmp/shop_x").mkdir(exist_ok=True)
for name, order in [("customers_x", "customer_id"),
                    ("orders_x", "order_id"),
                    ("items_x", "order_id, line")]:
    con.sql(f"""
        COPY (SELECT * FROM {name} ORDER BY {order})
        TO '/tmp/shop_x/{name}.parquet' (FORMAT parquet)""")
    n = con.sql(f"SELECT count(*) FROM '/tmp/shop_x/{name}.parquet'").fetchone()[0]
    print(f"{name:12} {n:10,} rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
customers_x     540,000 rows
orders_x      4,590,000 rows
items_x      10,052,280 rows
~~~
</details>

Each file holds Step 1's rows, sorted by its key.

The next cell numbers the copies the other way, copy after copy: order $j$'s copy $i$ gets $(i - 1)\,n + j$ with
$n = 25{,}500$, so the first 25,500 ids are the whole real shop once, the next 25,500 the shop again. It writes them to
`orders_a.parquet`, then reads both files' row groups with `parquet_metadata` (Lesson 10) and counts the groups whose
`ordered_on` range can hold a day of August 2024. A group can hold one unless its dates end before August 1 or start
after August 31: hence the two conditions `stats_min <= '2024-08-31'` and `stats_max >= '2024-08-01'`, on each group's
smallest and largest date.

**(a) Predict first,** in a text cell: which file lets a filter on August 2024 skip groups?
<!-- #endregion -->

```python
con.sql(f"""
    COPY (SELECT (c.i - 1) * 25500 + o.order_id AS order_id,
                 o.customer_id, o.ordered_on
          FROM orders AS o CROSS JOIN range(1, {K} + 1) AS c(i)
          ORDER BY order_id)
    TO '/tmp/shop_x/orders_a.parquet' (FORMAT parquet)""")
for name in ["orders_x", "orders_a"]:
    meta = f"parquet_metadata('/tmp/shop_x/{name}.parquet')"
    total = con.sql(f"""
        SELECT count(*) FROM {meta}
        WHERE path_in_schema = 'ordered_on'""").fetchone()[0]
    august = con.sql(f"""
        SELECT count(*) FROM {meta}
        WHERE path_in_schema = 'ordered_on'
          AND stats_min <= '2024-08-31'
          AND stats_max >= '2024-08-01'""").fetchone()[0]
    print(f"{name}.parquet: {august} of {total} row groups can hold August 2024")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
orders_x.parquet: 3 of 38 row groups can hold August 2024
orders_a.parquet: 38 of 38 row groups can hold August 2024
~~~
</details>

In `orders_x.parquet`, only 3 of the 38 row groups can hold August 2024, so a filter on it can skip the other 35: the
real ids grow with the dates (the Setup's 0), and $(j - 1)\,k + i$ keeps each order's copies together, so the file is in
date order. In `orders_a.parquet` all 38 groups can hold August: each row group holds more than 25,500 ids in a row, a
whole shop's worth, so it spans every date, and the filter can skip none. Both files hold 180 orders for each real
order's date; only their numbering and their order differ.
<!-- #endregion -->

### Your part: one day, the numbering for Lesson 16, and the picked orders

**(b)** Count the row groups of each file that can hold 2024-12-24, Christmas Eve, and the orders of that day in
`orders` and in `orders_x`. Predict first.

```python
# for name in ["orders_x", "orders_a"]:
#     meta = f"parquet_metadata('/tmp/shop_x/{name}.parquet')"
#     day = con.sql(f"""
#         SELECT count(*) FROM {meta}
#         WHERE path_in_schema = 'ordered_on'
#           AND stats_min <= ____
#           AND stats_max >= ____""").fetchone()[0]
#     print(f"{name}.parquet: {day} row groups can hold 2024-12-24")
# for name in ["orders", "orders_x"]:
#     n = con.sql(f"""
#         SELECT count(*) FROM {name}
#         WHERE ordered_on = '2024-12-24'""").fetchone()[0]
#     print(f"orders of 2024-12-24 in {name}: {n:,}")
```

**(c)** In a text cell: which of the two numberings should Lesson 16's files have, for its questions by month?

**(d)** Write Step 3's `orders_r` to `/tmp/shop_x/` twice: by `order_id` to `orders_r.parquet`, then by `ordered_on`
to `orders_r_date.parquet`, and count each file's row groups that can hold August 2024, as the given cell that wrote `orders_a.parquet` counts them.
Predict first. Then, in a text cell: for questions by month, in which order should a file of picked orders be written,
and why is it not (c)'s answer?

```python
# for file, order in [("orders_r", "____"), ("orders_r_date", "____")]:
#     con.sql(f"""
#         COPY (SELECT * FROM orders_r ORDER BY {order})
#         TO '/tmp/shop_x/{file}.parquet' (FORMAT parquet)""")
#     meta = f"parquet_metadata('/tmp/shop_x/{file}.parquet')"
#     total = con.sql(f"""
#         SELECT count(*) FROM {meta}
#         WHERE path_in_schema = 'ordered_on'""").fetchone()[0]
#     august = con.sql(f"""
#         SELECT count(*) FROM {meta}
#         WHERE path_in_schema = 'ordered_on'
#           AND stats_min <= '2024-08-31'
#           AND stats_max >= '2024-08-01'""").fetchone()[0]
#     print(f"{file}.parquet: {august} of {total} row groups can hold August 2024")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for name in ["orders_x", "orders_a"]:
    meta = f"parquet_metadata('/tmp/shop_x/{name}.parquet')"
    day = con.sql(f"""
        SELECT count(*) FROM {meta}
        WHERE path_in_schema = 'ordered_on'
          AND stats_min <= '2024-12-24'
          AND stats_max >= '2024-12-24'""").fetchone()[0]
    print(f"{name}.parquet: {day} row groups can hold 2024-12-24")
for name in ["orders", "orders_x"]:
    n = con.sql(f"""
        SELECT count(*) FROM {name}
        WHERE ordered_on = '2024-12-24'""").fetchone()[0]
    print(f"orders of 2024-12-24 in {name}: {n:,}")
~~~

~~~text
orders_x.parquet: 1 row groups can hold 2024-12-24
orders_a.parquet: 38 row groups can hold 2024-12-24
orders of 2024-12-24 in orders: 32
orders of 2024-12-24 in orders_x: 5,760
~~~

**(b)** In `orders_x.parquet`, the day's 5,760 orders, 180 copies of the real 32, lie side by side, in 1 row group. In
`orders_a.parquet` the day appears once in every copy, and every one of the 38 groups can hold it.

**(c)** By `order_id`, as `orders_x` is numbered: the shop's own order, by date, which lets a filter on a month or a day
skip row groups. A benchmark measures the file it is given, its order included.

**(d)** The cell, and what it prints:

~~~python
for file, order in [("orders_r", "order_id"), ("orders_r_date", "ordered_on")]:
    con.sql(f"""
        COPY (SELECT * FROM orders_r ORDER BY {order})
        TO '/tmp/shop_x/{file}.parquet' (FORMAT parquet)""")
    meta = f"parquet_metadata('/tmp/shop_x/{file}.parquet')"
    total = con.sql(f"""
        SELECT count(*) FROM {meta}
        WHERE path_in_schema = 'ordered_on'""").fetchone()[0]
    august = con.sql(f"""
        SELECT count(*) FROM {meta}
        WHERE path_in_schema = 'ordered_on'
          AND stats_min <= '2024-08-31'
          AND stats_max >= '2024-08-01'""").fetchone()[0]
    print(f"{file}.parquet: {august} of {total} row groups can hold August 2024")
~~~

~~~text
orders_r.parquet: 38 of 38 row groups can hold August 2024
orders_r_date.parquet: 3 of 38 row groups can hold August 2024
~~~

**(d)** By `order_id`, all 38 groups of `orders_r.parquet` can hold August: the new ids follow the picks, and the picks
jump about in date, so every group spans every date. By `ordered_on`, only 3 of 38, as in `orders_x.parquet`. So a file
of picked orders is written `ORDER BY ordered_on`. In (c), `order_id` was the right order because the copies' ids follow
the dates; the picks' ids do not, so with another generator the answer changes.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: Renumber the customers?

A colleague asks why Step 1 renumbered the customers, and not only the orders. Copies that keep `customer_id` are the
same `CROSS JOIN` without the new key: `SELECT o.customer_id FROM orders AS o CROSS JOIN range(1, {K} + 1) AS c(i)`.

**(a)** For the real `orders`, for `orders_x`, and for copies that keep `customer_id`, leaving the guests' orders out:
the customers who ordered, the most orders of one customer, and the orders a customer.

**(b)** In a text cell: Lesson 16 will time "each customer's orders, ranked". Which copies should it use, and why?

**(c)** In a text cell: when would the other copies be the right ones?

**Hint:** `GROUP BY customer_id` after `WHERE customer_id IS NOT NULL` gives each customer's orders; the copies that
keep `customer_id` can stand in a `FROM` as a subquery. Try the query once without the `WHERE` too.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
KEPT = f"""(SELECT o.customer_id
           FROM orders AS o CROSS JOIN range(1, {K} + 1) AS c(i))"""
print("copies      customers    most  per customer  guests' orders")
for name, source in [("real", "orders"), ("renumbered", "orders_x"),
                     ("kept", KEPT)]:
    customers, most, per = con.sql(f"""
        SELECT count(*), max(n), sum(n) / count(*)
        FROM (SELECT customer_id, count(*) AS n
              FROM {source}
              WHERE customer_id IS NOT NULL
              GROUP BY customer_id)""").fetchone()
    guests = con.sql(f"""
        SELECT count(*) FROM {source}
        WHERE customer_id IS NULL""").fetchone()[0]
    print(f"{name:10} {customers:>10,} {most:>7,} {per:13,.2f} {guests:>15,}")
~~~

~~~text
copies      customers    most  per customer  guests' orders
real            2,442      61          9.80           1,574
renumbered    439,560      61          9.80         283,320
kept            2,442  10,980      1,763.59         283,320
~~~

**(a)** Renumbered, the copies have 180 times the customers, and each one orders as the real ones do: at most 61
orders, 9.80 on average. Kept, the same 2,442 customers order 180 times as much: up to 10,980 orders, 1,763.59 on
average. Without `WHERE customer_id IS NOT NULL`, the guests' orders form one `NULL` group: 1,574 orders in the real
shop, 283,320 in either copies, more than any customer's, so it would top the ranking.

**(b)** The renumbered ones, `orders_x`: a shop 180 times bigger has more customers, each ordering as the real ones
do, and the ranking then groups 439,560 customers. With `customer_id` kept, it groups only 2,442, and each customer
orders 180 times as much as in the real shop.

**(c)** To test a query whose answers are known: with `customer_id` kept, each customer's count is exactly 180 times
the real one, so the result can be checked against the real shop's.
</details>
<!-- #endregion -->

### Exercise 2: A colleague's three copies

A colleague made three copies of the orders and their lines with the cell below, which keeps the old keys, and reports
the revenue of `orders_dup JOIN items_dup`.

```python
con.sql("""
    CREATE TABLE orders_dup AS
    SELECT o.*
    FROM orders AS o CROSS JOIN range(1, 4) AS c(i)""")
con.sql("""
    CREATE TABLE items_dup AS
    SELECT it.order_id, it.line, it.product_id, it.quantity,
           CAST(it.price_paid AS DECIMAL(8, 2)) AS price_paid
    FROM order_items AS it CROSS JOIN range(1, 4) AS c(i)""")
```

**(a)** The key test on `orders_dup`: its rows and its different `order_id`.

**(b)** The rows and the revenue of `orders_dup JOIN items_dup` on `order_id`. How many times the real revenue,
1,783,963.40, is it, and why?

**(c)** Fix the two statements and check the revenue again.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
rows, keys = con.sql("""
    SELECT count(*), count(DISTINCT order_id)
    FROM orders_dup""").fetchone()
print(f"orders_dup: {rows:,} rows, {keys:,} different order_id")
rows, revenue = con.sql("""
    SELECT count(*), sum(it.quantity * it.price_paid)
    FROM orders_dup AS o JOIN items_dup AS it ON it.order_id = o.order_id
    """).fetchone()
print(f"the join: {rows:,} rows, revenue {revenue:,}")
~~~

~~~text
orders_dup: 76,500 rows, 25,500 different order_id
the join: 502,614 rows, revenue 16,055,670.60
~~~

**(a)** 76,500 rows and only 25,500 different `order_id`: not a key. Each id is in three rows.

**(b)** 502,614 rows and a revenue of 16,055,670.60, 9 times the real one: each of a line's 3 copies joins all 3 copies
of its order. Three copies should give 3 times the revenue.

~~~python
con.sql("""
    CREATE OR REPLACE TABLE orders_dup AS
    SELECT (o.order_id - 1) * 3 + c.i AS order_id,
           o.customer_id, o.ordered_on
    FROM orders AS o CROSS JOIN range(1, 4) AS c(i)""")
con.sql("""
    CREATE OR REPLACE TABLE items_dup AS
    SELECT (it.order_id - 1) * 3 + c.i AS order_id,
           it.line, it.product_id, it.quantity,
           CAST(it.price_paid AS DECIMAL(8, 2)) AS price_paid
    FROM order_items AS it CROSS JOIN range(1, 4) AS c(i)""")
revenue = con.sql("""
    SELECT sum(it.quantity * it.price_paid)
    FROM orders_dup AS o JOIN items_dup AS it ON it.order_id = o.order_id
    """).fetchone()[0]
print(f"the join, renumbered: revenue {revenue:,}")
~~~

~~~text
the join, renumbered: revenue 5,351,890.20
~~~

**(c)** Both tables renumbered with $(j - 1) \cdot 3 + i$, each line joins its own copy of its order only: 5,351,890.20,
3 times the real revenue. Step 1's checks would have caught the mistake at once: the different `order_id` against the
orders.
</details>
<!-- #endregion -->

## Summary

- Synthetic data, here generated data, stand in for data we do not have, at the size a benchmark needs. Three
  generators made the shop 180 times larger, and each keeps only what it puts in.
- `CROSS JOIN range(1, {K} + 1) AS c(i)` made 180 copies of each row in one statement, and
  `(o.order_id - 1) * {K} + c.i` gave each copy a new key: 4,590,000 orders and 10,052,280 lines, each order's copies
  together, the lines pointing to their own copy. Sums came out 180 times the real ones and averages the same.
- Checks against what the generator promises: the key test, rows with no partner both ways (`LEFT JOIN`), the sums
  against the factor. A check passed shows only that this check finds nothing wrong.
- A row at a time, an `INSERT` for each row or through `executemany`: both took over 100 times as long as one
  statement on the same 5,000 rows; one seed drawn at once matched the same seed drawn in a loop.
- Resampling with a seed takes whole orders with their lines: the resampled shop's lines and revenue differ a little
  from 180 times the real ones, and the same seed gives the same picks again.
- Each column drawn apart kept each column's average but lost what goes with what: 513,184 orders with no line, an
  order with 13 lines, and a revenue a line of 38.83 against 31.94.
- `ORDER BY` when writing gives a file the order its filters need: in date order, only 3 of 38 row groups could
  hold August 2024; copy after copy, all 38. Picked orders need `ORDER BY ordered_on`: their ids do not follow the
  dates.
- Exercise 1: renumber the customers for a larger business; keep them for answers known. Exercise 2: copies with no new
  keys joined into 9 times the revenue.

On Colab, the files in `/tmp/shop_x/` end with the session. Lesson 16 makes them again with Steps 1 and 5's cells, and
times its queries on them.

The [exercise page](l15_exercises_data_at_scale.qmd) practises the same generators on a small shop, by hand and in boxes
that run SQL in the page.

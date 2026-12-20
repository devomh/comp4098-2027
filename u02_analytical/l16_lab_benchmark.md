---
title: "Lab: The Performance Benchmark: PostgreSQL and DuckDB on Ten Million Rows"
unit: "II"
lesson: 16
type: lab
runtime: colab
tags: [benchmark, PostgreSQL, DuckDB, EXPLAIN, EXPLAIN ANALYZE, query plan, index, timing, COPY]
difficulty: intermediate
duration: "80 mins"
---

# Lab: The Performance Benchmark: PostgreSQL and DuckDB on Ten Million Rows

**Goal:** load the same ten million rows into PostgreSQL and DuckDB, check that the two engines give the same answer
to each question, time four questions the same way in both, and read the plans that explain the verdicts. This lab goes
with the concept page
[The Performance Benchmark: PostgreSQL and DuckDB on Ten Million Rows](l16_concept_benchmark.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs PostgreSQL and makes Lesson 15's copies of the shop again, Step 1 loads the same rows into both engines, Step 2 checks that both give the same answer, Step 3 times four questions, Step 4 reads their plans, and the two exercises of *Your Turn* choose an engine for the shop's jobs and judge a colleague's benchmark. In class: the Setup and Steps 1 to 3; afterwards: Step 4 and the two exercises of *Your Turn*. Each Step runs given cells; then you predict, in a text cell, what your own cell will print, and run it. The Setup's cells that make tables, and Step 4's cell that shuffles the rows, run once: run a second time, they stop with an error, since their tables exist. To repeat one, restart the session and run the lab from the top.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u02_analytical/l16_lab_benchmark.ipynb)

**Start here:** run the Setup and Step 1 first, at the start of class: they take a few minutes. The PostgreSQL server
and the files in `/tmp/shop_x/` end with the Colab session; after a restart, run the lab again from the top.

## Setup

PostgreSQL is installed and started as in Lesson 7. There is no `jupysql` this time: since Lesson 9 the labs send SQL
from Python calls, so that the rows go on to a timer. The first cell installs the server, starts it and gives the user
`postgres` a password.

```python
!apt-get -y -qq install postgresql > /dev/null 2>&1
!service postgresql start > /dev/null
!sudo -u postgres psql -q -c "ALTER USER postgres PASSWORD 'postgres';"
```

The shop, its copies and its files are Lesson 15's cells, run again: a Colab session's files end with it. The first
of them reads the shop's six tables into DuckDB.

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

Lesson 6's shop: 25,500 orders and 55,846 lines, the rows the copies start from.
<!-- #endregion -->

The copies: each row 180 times, each copy with new keys, as in Step 1 of Lesson 15.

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

Each table is 180 times its source: 3,000 customers make 540,000, 25,500 orders make 4,590,000 and 55,846 lines make
10,052,280.
<!-- #endregion -->

Lesson 15's last step wrote the copies to Parquet, each file in the order of its key. This cell writes them again, to
`/tmp/shop_x/`, and counts each file's rows.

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

Each file holds its table's rows. These files are what Step 1 loads into both engines.
<!-- #endregion -->

The last cell of the Setup connects to the server and defines three helpers. `pg` is one client of the server; with
`autocommit`, each statement is its own transaction, as in Lesson 8. `run_pg` and `run_duck` send a question and fetch
its rows as a list, the same work in both engines. `best` times a question as Lesson 9 and Lesson 15 did: three runs,
its rows fetched each time, the shortest kept.

```python
import json
import timeit

import psycopg2

pg = psycopg2.connect("postgresql://postgres:postgres@localhost/postgres")
pg.autocommit = True                                # each statement on its own

def run_pg(sql):
    """Run one statement in PostgreSQL: a query's rows, as a list."""
    with pg.cursor() as cur:
        cur.execute(sql)
        return cur.fetchall() if cur.description else []

def run_duck(sql):
    """Run one query in DuckDB: its rows, as a list."""
    return con.sql(sql).fetchall()

def best(run, sql):
    """The best of three runs of a question, its rows fetched: seconds."""
    return min(timeit.repeat(lambda: run(sql), number=1, repeat=3))
```

## Step 1: The same rows in both engines

A benchmark starts from the same rows in each engine. PostgreSQL gets Lesson 7's definitions, with their types and
primary keys. It reads a CSV, so the cell first writes a CSV from each Parquet file, then loads it with `COPY`, as
Lesson 7's `load` did. `VACUUM ANALYZE` gathers the statistics that PostgreSQL's planner chooses a plan from
([section 4 of the concept page](l16_concept_benchmark.qmd)). DuckDB makes its tables from the same Parquet files.
Then the cell compares the two counts and the revenue.

**(a) Predict first,** in a text cell: after this cell, which engine's tables hold primary keys?

```python
run_pg("DROP TABLE IF EXISTS items_x, orders_x")
run_pg("""
    CREATE TABLE orders_x (
        order_id    INTEGER PRIMARY KEY,
        customer_id INTEGER,
        ordered_on  DATE)""")
run_pg("""
    CREATE TABLE items_x (
        order_id   INTEGER,
        line       INTEGER,
        product_id INTEGER,
        quantity   INTEGER,
        price_paid NUMERIC(8, 2),
        PRIMARY KEY (order_id, line))""")
for name in ["orders_x", "items_x"]:
    con.sql(f"""
        COPY (SELECT * FROM '/tmp/shop_x/{name}.parquet')
        TO '/tmp/shop_x/{name}.csv' (HEADER)""")       # a CSV for PostgreSQL
    run_pg(f"COPY {name} FROM '/tmp/shop_x/{name}.csv' (FORMAT csv, HEADER)")
    run_pg(f"VACUUM ANALYZE {name}")              # statistics for the planner
    con.sql(f"""
        CREATE OR REPLACE TABLE {name} AS
        SELECT * FROM '/tmp/shop_x/{name}.parquet'""")
CHECK = {"orders_x": "SELECT count(*) FROM orders_x",
         "items_x": "SELECT count(*) FROM items_x",
         "revenue": "SELECT sum(quantity * price_paid) FROM items_x"}
for what, sql in CHECK.items():
    print(f"{what:9} PostgreSQL {run_pg(sql)[0][0]:>15,}"
          f"   DuckDB {run_duck(sql)[0][0]:>15,}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
orders_x  PostgreSQL       4,590,000   DuckDB       4,590,000
items_x   PostgreSQL      10,052,280   DuckDB      10,052,280
revenue   PostgreSQL  321,113,412.00   DuckDB  321,113,412.00
~~~
</details>

The same 4,590,000 orders and 10,052,280 lines in both engines, and the same revenue to the cent, 321,113,412.00: the
rows came from the same files. The counts and the sum are Lesson 15's checks of a loaded table.
<!-- #endregion -->

### Your part: the keys, the orders and the types

**(b)** In a new cell, count the different `order_id` of `items_x` in each engine, and print order 2,345,678's lines
from each. Predict first, in a text cell: how many different orders?

```python
# sql = "SELECT count(DISTINCT ____) FROM items_x"
# print(f"different orders: PostgreSQL {run_pg(sql)[0][0]:,}"
#       f"   DuckDB {run_duck(sql)[0][0]:,}")
# sql = "SELECT * FROM items_x WHERE order_id = ____ ORDER BY line"
# for row in run_pg(sql):
#     print("PostgreSQL", *row)
# for row in run_duck(sql):
#     print("DuckDB    ", *row)
```

**(c)** Run `DESCRIBE items_x` in DuckDB. In a text cell: what is the type of `order_id` there, and what is it in
PostgreSQL's definition above?

```python
# for row in run_duck("____ items_x"):
#     print(f"{row[0]:11} {row[1]}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** PostgreSQL's: the cell defined its two tables with their primary keys before the rows arrived. DuckDB's tables
take the Parquet file's columns, their names and types, and no key.

**(b)**

~~~python
sql = "SELECT count(DISTINCT order_id) FROM items_x"
print(f"different orders: PostgreSQL {run_pg(sql)[0][0]:,}"
      f"   DuckDB {run_duck(sql)[0][0]:,}")
sql = "SELECT * FROM items_x WHERE order_id = 2345678 ORDER BY line"
for row in run_pg(sql):
    print("PostgreSQL", *row)
for row in run_duck(sql):
    print("DuckDB    ", *row)
~~~

~~~text
different orders: PostgreSQL 4,590,000   DuckDB 4,590,000
PostgreSQL 2345678 1 14 1 10.99
PostgreSQL 2345678 2 8 3 5.99
DuckDB     2345678 1 14 1 10.99
DuckDB     2345678 2 8 3 5.99
~~~

The lines name 4,590,000 different orders in each engine, as many as `orders_x` holds. Order 2,345,678 has the same
two lines in both.

**(c)**

~~~python
for row in run_duck("DESCRIBE items_x"):
    print(f"{row[0]:11} {row[1]}")
~~~

~~~text
order_id    BIGINT
line        BIGINT
product_id  BIGINT
quantity    BIGINT
price_paid  DECIMAL(8,2)
~~~

`order_id` is a `BIGINT` in DuckDB, which took the type from the file, and an `INTEGER` in PostgreSQL, from its
definition: the same values, another width.
</details>
<!-- #endregion -->

## Step 2: The same answer first

The benchmark's four questions: the revenue of each month, which joins the two tables; the ten customers with the most
orders, ranked; one product's lines, counted and summed; and one order's lines, found by its key. The cell runs each in
both engines and compares the rows: a time means something only for two engines that did the same work.

```python
QUESTIONS = {
    "revenue by month": """
        SELECT extract(year FROM o.ordered_on) AS year,
               extract(month FROM o.ordered_on) AS month,
               sum(it.quantity * it.price_paid) AS revenue
        FROM orders_x AS o JOIN items_x AS it ON it.order_id = o.order_id
        GROUP BY year, month ORDER BY year, month""",
    "customers ranked": """
        WITH n AS (SELECT customer_id, count(*) AS orders FROM orders_x
                   WHERE customer_id IS NOT NULL GROUP BY customer_id)
        SELECT customer_id, orders,
               rank() OVER (ORDER BY orders DESC) AS place
        FROM n ORDER BY place, customer_id LIMIT 10""",
    "one product's lines": """
        SELECT count(*), sum(quantity) FROM items_x WHERE product_id = 17""",
    "one order's lines": """
        SELECT * FROM items_x WHERE order_id = 2345678 ORDER BY line""",
}
for name, sql in QUESTIONS.items():
    print(f"{name:20} same answer: {run_pg(sql) == run_duck(sql)}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
revenue by month     same answer: True
customers ranked     same answer: True
one product's lines  same answer: True
one order's lines    same answer: True
~~~
</details>

Each question gets the same rows in both engines, so Step 3 can compare their times. The SQL was written for that:
`extract(year FROM ...)` exists in both engines, and `ORDER BY place, customer_id` leaves no tie, so the ten customers
are the same ten in both.
<!-- #endregion -->

A colleague's four tries at another question, the average quantity of a line, and at the two customers with the highest
ids. The cell compares each try's answer in the two engines, and prints both answers when they differ.

**(a) Predict first,** in a text cell: which tries will get a different answer in the two engines?

```python
TRIES = {
    "average quantity, sum / count": "SELECT sum(quantity) / count(*) FROM items_x",
    "average quantity, avg": "SELECT avg(quantity) FROM items_x",
    "average quantity, cast": """
        SELECT CAST(avg(quantity) AS DECIMAL(8, 2)) FROM items_x""",
    "customers, highest id first": """
        SELECT customer_id, count(*) FROM orders_x
        GROUP BY customer_id ORDER BY customer_id DESC LIMIT 2""",
}
for name, sql in TRIES.items():
    pg_rows, duck_rows = run_pg(sql), run_duck(sql)
    print(f"{name:30} same answer: {pg_rows == duck_rows}")
    if pg_rows != duck_rows:
        print("    PostgreSQL:", *pg_rows[0], "  DuckDB:", *duck_rows[0])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
average quantity, sum / count  same answer: False
    PostgreSQL: 1   DuckDB: 1.8836084947892417
average quantity, avg          same answer: False
    PostgreSQL: 1.8836084947892418   DuckDB: 1.8836084947892417
average quantity, cast         same answer: True
customers, highest id first    same answer: False
    PostgreSQL: None 283320   DuckDB: 539820 10
~~~
</details>

The same SQL, two answers. `sum(quantity) / count(*)` divides two integers: PostgreSQL keeps the whole part, 1, and
DuckDB divides. `avg` of integers is a decimal `numeric` in PostgreSQL and a binary `DOUBLE` in DuckDB, each rounded to
its own digits, so their last digits differ. With `ORDER BY ... DESC`, PostgreSQL puts `NULL` first, here the guests'
283,320 orders, and DuckDB puts it last. The cast gives both engines one type and one value.
<!-- #endregion -->

### Your part: the same answer, and why first

**(b)** In a new cell, change each try that differs until `run_pg(sql) == run_duck(sql)`. The cell below also tries
`round(avg(quantity), 2)` and prints the type of each engine's value. Predict first: does `round` alone give the same
answer?

```python
# sql = "SELECT round(avg(quantity), 2) FROM items_x"
# pg_value, duck_value = run_pg(sql)[0][0], run_duck(sql)[0][0]
# print("round: PostgreSQL", pg_value, type(pg_value).__name__,
#       "  DuckDB", duck_value, type(duck_value).__name__,
#       "  same answer:", pg_value == duck_value)
# FIXED = {
#     "average quantity": "SELECT ____ FROM items_x",
#     "customers, highest id first": """
#         SELECT customer_id, count(*) FROM orders_x
#         GROUP BY customer_id ORDER BY customer_id DESC ____ LIMIT 2""",
# }
# for name, sql in FIXED.items():
#     pg_rows, duck_rows = run_pg(sql), run_duck(sql)
#     print(f"{name:28} same answer: {pg_rows == duck_rows}  first row:",
#           *pg_rows[0])
```

**(c)** In a text cell: why must the answer check come before any time?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** The first, the second and the fourth: only the cast gets the same answer.

**(b)**

~~~python
sql = "SELECT round(avg(quantity), 2) FROM items_x"
pg_value, duck_value = run_pg(sql)[0][0], run_duck(sql)[0][0]
print("round: PostgreSQL", pg_value, type(pg_value).__name__,
      "  DuckDB", duck_value, type(duck_value).__name__,
      "  same answer:", pg_value == duck_value)
FIXED = {
    "average quantity": "SELECT CAST(avg(quantity) AS DECIMAL(8, 2)) FROM items_x",
    "customers, highest id first": """
        SELECT customer_id, count(*) FROM orders_x
        GROUP BY customer_id ORDER BY customer_id DESC NULLS LAST LIMIT 2""",
}
for name, sql in FIXED.items():
    pg_rows, duck_rows = run_pg(sql), run_duck(sql)
    print(f"{name:28} same answer: {pg_rows == duck_rows}  first row:",
          *pg_rows[0])
~~~

~~~text
round: PostgreSQL 1.88 Decimal   DuckDB 1.88 float   same answer: False
average quantity             same answer: True  first row: 1.88
customers, highest id first  same answer: True  first row: 539820 10
~~~

`round` alone prints 1.88 in both and still differs: PostgreSQL returns a `Decimal`, and DuckDB a `float`, the binary
number nearest 1.88, since 1.88 has no exact binary form. Python's `==` tells the two apart. `CAST(avg(quantity) AS
DECIMAL(8, 2))` gives both a `Decimal`, 1.88, and fixes the first two tries. For the customers, `NULLS LAST` puts the
guests' `NULL` last in PostgreSQL too; `NULLS FIRST` in both would also do.

**(c)** Two engines that answer differently are doing different work, so their times compare nothing. The check also
runs each question once, its first run, which Step 3's best of three then leaves out.
</details>
<!-- #endregion -->

## Step 3: Timing, the same way

Each question is timed in each engine with `best`: three runs, its rows fetched each time, the shortest kept. Step 2's
answer check was each question's first run, and it is left out. The cell takes a minute or two. It prints verdicts, not
seconds: the seconds change with the machine, and from one run to the next.

**(a) Predict first,** in a text cell: which engine will be faster for each question?

```python
times = {}
for name, sql in QUESTIONS.items():
    times[name] = best(run_pg, sql), best(run_duck, sql)
    pg_s, duck_s = times[name]
    print(f"{name:20} faster: {'DuckDB' if duck_s < pg_s else 'PostgreSQL'}")
first_three = [pg_s / duck_s > 3 for pg_s, duck_s in list(times.values())[:3]]
print(f"DuckDB over 3 times faster on the first three: {all(first_three)}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
revenue by month     faster: DuckDB
customers ranked     faster: DuckDB
one product's lines  faster: DuckDB
one order's lines    faster: PostgreSQL
DuckDB over 3 times faster on the first three: True
~~~
</details>

On this machine, on these rows, best of three: DuckDB was over 3 times faster on each of the first three questions, which
read every row of a table, and PostgreSQL was faster on one order's lines, two rows found by the key. Step 4 reads the
plans behind each verdict.
<!-- #endregion -->

A colleague timed `con.sql(sql)` alone. For a query, `con.sql` returns a relation, and runs nothing until its rows are
asked for. This cell times it the way `best` does, and compares it with the time of the revenue by month, its rows
fetched, from the cell above.

```python
sql = QUESTIONS["revenue by month"]
rel = con.sql(sql)                                  # no rows asked for yet
print(type(rel).__name__)
lazy_s = min(timeit.repeat(lambda: con.sql(sql), number=1, repeat=3))
fetched_s = times["revenue by month"][1]
print(f"con.sql alone over 100 times quicker: {fetched_s > 100 * lazy_s}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
DuckDBPyRelation
con.sql alone over 100 times quicker: True
~~~
</details>

`con.sql` alone built a `DuckDBPyRelation` and answered no question, in under a hundredth of the time of the question
with its rows fetched. A timer holds what it runs, and here it ran no query.
<!-- #endregion -->

### Your part: the ratios, and what the timer held

**(b)** In a new cell, compute each question's ratio, PostgreSQL's best over DuckDB's, and print whether it is over 3.
In a text cell: what do the ratios depend on, besides the engines?

```python
# for name, (pg_s, duck_s) in times.items():
#     print(f"{name:20} PostgreSQL / DuckDB over 3: {____ > 3}")
```

**(c)** In a text cell: a colleague timed `con.sql(sql)` and found DuckDB thousands of times faster than PostgreSQL.
What did the timer hold?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** DuckDB for the revenue by month, the customers ranked and one product's lines; PostgreSQL for one order's
lines.

**(b)**

~~~python
for name, (pg_s, duck_s) in times.items():
    print(f"{name:20} PostgreSQL / DuckDB over 3: {pg_s / duck_s > 3}")
~~~

~~~text
revenue by month     PostgreSQL / DuckDB over 3: True
customers ranked     PostgreSQL / DuckDB over 3: True
one product's lines  PostgreSQL / DuckDB over 3: True
one order's lines    PostgreSQL / DuckDB over 3: False
~~~

The cell prints the verdicts, not the ratios, which change from run to run. The fourth ratio is under 1: PostgreSQL was
faster on one order's lines. The ratios depend on the machine (here Colab's 2 processors), the rows, the versions
(PostgreSQL 16.16, DuckDB 1.3.2) and their settings.

**(c)** A relation built and no question run: `con.sql(sql)` alone does not run a query until its rows are fetched,
as the `DuckDBPyRelation` cell above shows. PostgreSQL's time held the question and its rows.
</details>
<!-- #endregion -->

## Step 4: What the plans say

A plan is the tree of steps an engine chose for a question. `pg_plan` prints PostgreSQL's `EXPLAIN`, its costs off and
its `Key:` lines left out, and narrows PostgreSQL's indent from 6 spaces a step to 4, so that a deep plan fits its box.
`duck_plan` reads DuckDB's plan as JSON and prints a step a line; it calls itself for each
step below, and leaves the `PROJECTION`s out. Neither runs the question. Read a plan from the most indented step up:
each step passes its rows to the step above it.

```python
def pg_plan(sql):
    """PostgreSQL's plan for a question, without running it."""
    for (line,) in run_pg("EXPLAIN (COSTS OFF) " + sql):
        if "Key:" not in line:                      # its keys left out
            print(line.replace(" " * 6, " " * 4))   # a step 4 wide, not 6

def duck_plan(sql, node=None, depth=0):
    """DuckDB's plan, a step a line, its PROJECTIONs left out."""
    if node is None:
        text = con.sql("EXPLAIN (FORMAT json) " + sql).fetchone()[1]
        node = json.loads(text)[0]
    name = node["name"].strip()
    if name != "PROJECTION":
        info = node.get("extra_info", {})
        line = "  " * depth + name
        if "Table" in info:
            cols = info["Projections"]
            cols = cols if isinstance(cols, str) else ", ".join(cols)
            line += f" {info['Table']}: {cols}"
        print(line)
        if "Filters" in info:
            print("  " * depth + f"  filter: {info['Filters']}")
        depth += 1
    for child in node["children"]:                  # the steps below it
        duck_plan(sql, child, depth)

pg_plan(QUESTIONS["revenue by month"])
print()
duck_plan(QUESTIONS["revenue by month"])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Finalize GroupAggregate
  ->  Gather Merge
      Workers Planned: 2
      ->  Sort
          ->  Partial HashAggregate
              ->  Parallel Hash Join
                  Hash Cond: (it.order_id = o.order_id)
                  ->  Parallel Seq Scan on items_x it
                  ->  Parallel Hash
                      ->  Parallel Seq Scan on orders_x o

ORDER_BY
  PERFECT_HASH_GROUP_BY
    HASH_JOIN
      SEQ_SCAN items_x: order_id, quantity, price_paid
      SEQ_SCAN orders_x: order_id, ordered_on
~~~
</details>

PostgreSQL's plan for the revenue by month, then DuckDB's. DuckDB's scans name the columns they read: three of the five
columns of `items_x`, and two of the three of `orders_x`.
<!-- #endregion -->

**(a)** In a text cell: which step of PostgreSQL's plan runs first, and which step joins the two tables in each engine?

**(b) Predict first,** in a text cell: for one product's lines and for one order's lines, does PostgreSQL read all the
pages of `items_x`, or a few? Why?

`pages` runs a question in PostgreSQL with `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)` and adds the pages its plan read,
from memory and from disk. The cell prints them for the two questions on `items_x` alone, with each engine's plan.

```python
def pages(sql):
    """Run a question in PostgreSQL: the pages its plan read."""
    plan = run_pg("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) " + sql)[0][0][0]
    return plan["Plan"]["Shared Hit Blocks"] + plan["Plan"]["Shared Read Blocks"]

for name in ["one product's lines", "one order's lines"]:
    sql = QUESTIONS[name]
    print(f"{name}: PostgreSQL read {pages(sql):,} pages")
    pg_plan(sql)
    duck_plan(sql)
limit_pages = pages("SELECT * FROM items_x LIMIT 1")
print("LIMIT 1, under 100 pages read:", limit_pages < 100)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
one product's lines: PostgreSQL read 64,048 pages
Finalize Aggregate
  ->  Gather
      Workers Planned: 2
      ->  Partial Aggregate
          ->  Parallel Seq Scan on items_x
              Filter: (product_id = 17)
UNGROUPED_AGGREGATE
  SEQ_SCAN items_x: quantity
    filter: product_id=17
one order's lines: PostgreSQL read 4 pages
Index Scan using items_x_pkey on items_x
  Index Cond: (order_id = 2345678)
ORDER_BY
  SEQ_SCAN items_x: order_id, line, product_id, quantity, price_paid
    filter: order_id=2345678
LIMIT 1, under 100 pages read: True
~~~
</details>

For one product's lines, PostgreSQL read 64,048 pages, every page of `items_x`, by a whole-table scan with a filter.
DuckDB's scan names one column to read, `quantity`, besides its filter on `product_id`. For one order's lines,
PostgreSQL read 4 pages through `items_x_pkey`, the index of the primary key. A whole-table scan stops when the step
above needs no more rows: with `LIMIT 1` it read under 100 pages.
<!-- #endregion -->

DuckDB found one order's lines with a scan and a filter, and no index. Its tables keep, for each row group, each
column's minimum and maximum; on rows in key order, the filter skips the row groups whose range excludes the key. This
cell makes `items_s`, the same rows shuffled, then looks up 100 orders by `order_id` in each table, three times.

```python
con.sql("""
    CREATE TABLE items_s AS
    SELECT * FROM items_x ORDER BY hash(order_id, line)""")    # shuffled
ids = [2345678 - 4590 * j for j in range(100)]                  # 100 orders

def lookups(table):
    sql = "SELECT * FROM {} WHERE order_id = {} ORDER BY line"
    return [run_duck(sql.format(table, i)) for i in ids]

print(f"the same lines: {lookups('items_x') == lookups('items_s')}")
in_order = min(timeit.repeat(lambda: lookups("items_x"), number=1, repeat=3))
shuffled = min(timeit.repeat(lambda: lookups("items_s"), number=1, repeat=3))
print(f"in key order over 3 times faster: {shuffled > 3 * in_order}")
duck_plan("SELECT * FROM items_s WHERE order_id = 2345678 ORDER BY line")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
the same lines: True
in key order over 3 times faster: True
ORDER_BY
  SEQ_SCAN items_s: order_id, line, product_id, quantity, price_paid
    filter: order_id=2345678
~~~
</details>

The two tables give the same lines to the 100 lookups. In key order, best of three, the lookups were over 3 times faster
than on the shuffled rows, and the plan is the same scan with the same filter.
<!-- #endregion -->

### Your part: the plans, read

**(c)** Print PostgreSQL's plan for the customers ranked. In a text cell: which table is read, and how? Which steps
group the orders, and which step ranks the customers?

```python
# pg_plan(QUESTIONS[____])
```

**(d)** In a text cell: why did the shuffled rows slow DuckDB's lookups, and not change its plan?

**(e)** In a new cell, print each line of `EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF)` for one product's
lines. In a text cell: how many rows and loops does the `Partial Aggregate` show, how many rows does `Gather`
receive, and why?

```python
# sql = "EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF) " + ____
# for (line,) in run_pg(sql):
#     print(line)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** In PostgreSQL's plan, the most indented step, `Parallel Seq Scan on orders_x o`, runs first: its rows build the
`Parallel Hash`. Then `Parallel Seq Scan on items_x it` reads the lines, and each line probes the hash. The join is
`Parallel Hash Join` in PostgreSQL and `HASH_JOIN` in DuckDB, where the two scans, printed at one depth, both feed it.

**(b)** One product's lines: all the pages, since no index leads to a `product_id`. One order's lines: a few, through
the primary key's index, as the cell's lines show.

**(c)**

~~~python
pg_plan(QUESTIONS["customers ranked"])
~~~

~~~text
Limit
  ->  Sort
      ->  WindowAgg
          ->  Sort
              ->  Subquery Scan on n
                  ->  Finalize GroupAggregate
                      ->  Gather Merge
                          Workers Planned: 2
                          ->  Sort
                              ->  Partial HashAggregate
                                  ->  Parallel Seq Scan on orders_x
                                      Filter: (customer_id IS NOT NULL)
~~~

`orders_x` is read whole, by a `Parallel Seq Scan` with its filter on `customer_id`. `Partial HashAggregate` and
`Finalize GroupAggregate` group the orders by customer, and `WindowAgg` ranks the customers.

**(d)** The plan names a scan with a filter either way: it does not depend on the order of the rows. On the shuffled
rows, each row group's minimum and maximum of `order_id` span nearly every key, so the filter skips none of them, and
each lookup reads them all.

**(e)**

~~~python
sql = ("EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF) "
       + QUESTIONS["one product's lines"])
for (line,) in run_pg(sql):
    print(line)
~~~

~~~text
Finalize Aggregate (actual rows=1 loops=1)
  ->  Gather (actual rows=3 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        ->  Partial Aggregate (actual rows=1 loops=3)
              ->  Parallel Seq Scan on items_x (actual rows=10560 loops=3)
                    Filter: (product_id = 17)
                    Rows Removed by Filter: 3340200
~~~

The `Partial Aggregate` shows 1 row a loop and 3 loops, two workers and the leader: each counts and sums the lines of
its own part of `items_x`, and passes one row. `Gather` receives their rows times their loops, 1 times 3: the 3 rows it
shows, a partial count and sum from each loop, which `Finalize Aggregate` adds up into the question's one row.
</details>
<!-- #endregion -->

### To read later: an index, and the sizes

This cell builds an index on `product_id`, runs one product's lines with it, and drops it again, so the tables are Step
1's. Then it prints the sizes of the CSV, the Parquet file, PostgreSQL's table and the index of its primary key.
[Three more things, on the concept page](l16_concept_benchmark.qmd#to-read-later) explains them.

```python
run_pg("CREATE INDEX items_product ON items_x (product_id)")
sql = QUESTIONS["one product's lines"]
print(f"one product's lines, indexed: PostgreSQL read {pages(sql):,} pages")
pg_plan(sql)
n = run_pg("SELECT count(*) FROM items_x WHERE product_id = 17")[0][0]
on = run_pg("""SELECT count(DISTINCT (ctid::text::point)[0])
               FROM items_x WHERE product_id = 17""")[0][0]   # ctid: (page, slot)
print(f"product 17: {n:,} lines on {on:,} pages")
run_pg("DROP INDEX items_product")                  # Step 1's tables again
sizes = [Path("/tmp/shop_x/items_x.csv").stat().st_size,
         Path("/tmp/shop_x/items_x.parquet").stat().st_size,
         *run_pg("SELECT pg_relation_size('items_x'),"
                 " pg_relation_size('items_x_pkey')")[0]]
for what, size in zip(["CSV", "Parquet", "table", "index"], sizes):
    print(f"{what:8} {size / 1e6:4,.0f} MB")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
one product's lines, indexed: PostgreSQL read 788 pages
Aggregate
  ->  Bitmap Heap Scan on items_x
      Recheck Cond: (product_id = 17)
      ->  Bitmap Index Scan on items_product
          Index Cond: (product_id = 17)
product 17: 31,680 lines on 758 pages
CSV       205 MB
Parquet    28 MB
table     525 MB
index     226 MB
~~~
</details>

With the index, PostgreSQL read 788 pages instead of 64,048: the 758 table pages that hold product 17's 31,680 lines,
and 30 pages of the index. The same lines take 205 MB as a CSV, 28 MB as a Parquet file and 525 MB as PostgreSQL's
table, whose primary key's index takes 226 MB more.
<!-- #endregion -->

## Your Turn

### Exercise 1: Which engine for the shop?

The shop has three jobs:

1. a buyer opens an order to see its lines;
2. the manager reads the revenue by month, each morning;
3. on a sales day, hundreds of buyers pay at once, and each order is written with its lines.

For each job, choose an engine, and name the verdict of Step 3 that supports the choice, or say why none does. Then
name one question to add to the benchmark before deciding job 3.

<!-- #region -->
*Your answers, in this text cell:*

(1)

(2)

(3)

A question to add:
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(1)** PostgreSQL: Step 3's "one order's lines", where PostgreSQL was faster; and the order is written there in the
first place.

**(2)** DuckDB: Step 3's "revenue by month", where DuckDB was over 3 times faster, on a copy of the orders in files,
loaded as Step 1 loaded both engines.

**(3)** PostgreSQL, by Lessons 8 and 10, not by a time: its locks let many clients write at once, and DuckDB allows one
writing program. No step of this benchmark wrote a row, or ran more than one client. The question to add: many clients
writing orders with their lines at once, timed in each engine.
</details>
<!-- #endregion -->

### Exercise 2: A colleague's benchmark

A colleague's cell, which reports `t_pg / t_duck` as DuckDB's advantage:

~~~
q = "SELECT sum(quantity) / count(*) FROM items_x"
t_pg = timeit.timeit(lambda: run_pg(q), number=1)
t_duck = timeit.timeit(lambda: con.sql(q), number=1)
print(t_pg / t_duck)
~~~

**(a)** In a text cell: name three faults of this benchmark.

**(b)** Fix the cell and run it: print whether the two answers are the same, the answer, and which engine is faster.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** `con.sql(q)` alone runs nothing, so DuckDB's time holds no question; each engine runs once, its first run; and
the two answers differ, as Step 2's first try showed.

**(b)**

~~~python
q = "SELECT CAST(avg(quantity) AS DECIMAL(8, 2)) FROM items_x"
print("same answer:", run_pg(q) == run_duck(q), *run_pg(q)[0])
t_pg, t_duck = best(run_pg, q), best(run_duck, q)
print("faster:", "DuckDB" if t_duck < t_pg else "PostgreSQL")
print("DuckDB over 3 times faster:", t_pg > 3 * t_duck)
pg_plan(q)
duck_plan(q)
~~~

~~~text
same answer: True 1.88
faster: DuckDB
DuckDB over 3 times faster: True
Finalize Aggregate
  ->  Gather
      Workers Planned: 2
      ->  Partial Aggregate
          ->  Parallel Seq Scan on items_x
UNGROUPED_AGGREGATE
  SEQ_SCAN items_x: quantity
~~~

The same answer in both, 1.88. On this machine, best of three, DuckDB was over 3 times faster: its scan reads one
column of `items_x`, `quantity`, and PostgreSQL's whole-table scan reads every page of whole rows.
</details>
<!-- #endregion -->

## Summary

- A benchmark times the same questions on the same rows in each engine, on one machine: here PostgreSQL 16.16 and
  DuckDB 1.3.2 on Colab's 2 processors, loaded from the same Parquet files and checked, 4,590,000 orders, 10,052,280
  lines and a revenue of 321,113,412.00 in both.
- The same SQL can give two answers: `/` between integers, `avg`'s two types, `NULL` first or last with `DESC`. The
  rows are compared first, and the SQL changed until both engines agree; `CAST(... AS DECIMAL(8, 2))` and `NULLS LAST`
  did it here.
- A time from Python holds what the timer runs: `run_pg` and `run_duck` fetch the rows, `con.sql` alone runs nothing,
  and `best` keeps the shortest of three runs after the answer check.
- On this machine, best of three, DuckDB was over 3 times faster on the three questions that read every row of a table,
  and PostgreSQL was faster on one order's lines, found by its key.
- A plan, read from the most indented step up, explains the verdicts: PostgreSQL's whole-table scan read all 64,048
  pages of `items_x` for one product's lines, and its key's index 4 pages for one order's lines; DuckDB's scans read
  only the columns a question names, and its lookups were over 3 times faster on rows in key order than shuffled.
- Exercises 1 and 2 apply this to the shop's jobs and to a colleague's cell.

The [exercise page](l16_exercises_benchmark.qmd) practises the same ideas on a small shop, by hand and in boxes that run
SQL in the page.

# Lesson 16: The Performance Benchmark: PostgreSQL and DuckDB on Ten Million Rows

## Learning objectives

By the end of this lesson you will be able to:

- **Run** a benchmark of two engines on the same data: (a) load the same rows into each, from the same files, and check them; (b) check that a question gets the same answer in both, and change its SQL until it does; (c) time each question the same way, its rows fetched, the best of three runs. *(Apply)*
- **Read** a query plan: (a) PostgreSQL's and DuckDB's `EXPLAIN`, from the most indented step up, naming each step's table, how it is read and what it passes on; (b) work out by hand the pages a whole-table scan and an index scan read (Lesson 9's pages), and the rows each step of `EXPLAIN ANALYZE` passes. *(Apply)*
- **Diagnose** a benchmark that misleads (answers that differ, a DuckDB result never fetched, a first or single run, a time from another machine), and explain a measured difference by its plan: the pages and columns read, an index, the order of the rows. *(Analyze)*
- **Choose** an engine for each job of a workload from measured verdicts, and state what the verdicts do not cover: the machine, the data, the settings, one client reading, writes and many clients. *(Evaluate)*

> **Where this sits:** the last lesson of Module 2. Lesson 15 made the shop large enough to measure; this lesson measures PostgreSQL and DuckDB on it, and Lesson 17 opens Module 3.

> **Practice:** Lab --- The performance benchmark · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters and sections 1 to 5, with the lab's Setup and Steps 1 to 3. Start Setup and Step 1 at the class's opening: they take a few minutes. This page quotes whole the given cells it needs, Step 4's included, so the class needs no Step it has not run. For afterwards: **Three more things**, the common errors and the frequent question; the lab's Step 4 and its two exercises; and the exercise page.

Lesson 15 made the shop ten million order lines long and wrote them to Parquet files in key order; this lesson loads those files into both engines, asks them the same questions and times the answers.

## Why this matters

**Which is faster?** The table "Which system for which job" of Lesson 1 sent the analysis to DuckDB and the recording of changes (an earthquake corrected, a seat taken) to PostgreSQL, and Lesson 9 promised that Module 2 would measure the choice. Here is the measurement:

**"On the same ten million lines, DuckDB answered three questions over 3 times faster than PostgreSQL, and PostgreSQL answered the fourth faster than DuckDB."** Step 3 of the lab times the four questions: 3 of them go to DuckDB, each by a margin of over 3 times, and the fourth goes to PostgreSQL.

So "which is faster" has no answer without the question, the data and the machine: on the same ten million lines, each engine wins a question. And before any time, a plainer question: do both engines give the same answer? In Step 2 of the lab the same SQL on the same rows gives the average quantity a line as 1 in PostgreSQL and 1.8836084947892417 in DuckDB. A time for each would compare two different answers.

Four questions for this lesson: what makes a comparison fair, why the same SQL can answer differently in two engines, what a timer must hold, and how a plan says why one engine took longer. Section 5 then chooses an engine for each job, from what was measured.

## 1. What a benchmark compares

A **benchmark** times the same questions on the same rows in each engine, on one machine, after checking that both engines give the same answer. Each of its rules closes a way for the times to mislead: the rows loaded from the same files and checked (their counts and a sum); each answer compared before any time; each question timed the same way; the versions, the machine and the settings stated. Its verdict holds for those, and for nothing it did not run.

**The same rows.** The lab's Setup makes Lesson 15's copies again (the shop's orders and lines, 180 copies of each, written to Parquet files in `/tmp/shop_x/`), and Step 1 of the lab loads the same files into both engines and checks them:

``` python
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

``` text
orders_x  PostgreSQL       4,590,000   DuckDB       4,590,000
items_x   PostgreSQL      10,052,280   DuckDB      10,052,280
revenue   PostgreSQL  321,113,412.00   DuckDB  321,113,412.00
```

PostgreSQL's tables get Lesson 7's types and primary keys, and their rows come from a CSV that DuckDB writes from each Parquet file; `COPY ... FROM` loads it in one statement. DuckDB makes its two tables from the Parquet files themselves. Then Lesson 15's checks, in both engines: 4,590,000 orders, 10,052,280 lines and a revenue of 321,113,412.00, the same in each. The `VACUUM ANALYZE` after each load gathers the statistics PostgreSQL's planner chooses a plan from (section 4).

**The four questions.** The lab's dict `QUESTIONS` holds four questions, each chosen for a kind of work:

- *revenue by month*: a summary over every line, by a join of the lines to their orders, the analytical work of Lesson 1;
- *customers ranked*: each customer's orders counted and the customers ranked, a question Lesson 15's Exercise 1 of the lab promised;
- *one product's lines*: the lines of one product, a filter on a column that no index covers;
- *one order's lines*: the lines of one order, found by its key, what an order's page asks.

**The rules, and what each one prevents.**

| Rule | What goes wrong without it |
|----|----|
| The same rows in both, loaded from the same files and checked | one engine answers over other rows, and its time is for other work |
| The same answer first (section 2) | the engine with the shorter time may be answering another question |
| The same work timed: the rows fetched, the best of three runs after a first one (section 3) | one timer holds less work than the other, or one slow run decides |
| One machine, its versions and settings said | a time from another machine compares the machines, not the engines |
| The verdict scoped to them | a verdict on these rows is read as a rule for every machine and workload |

This lab's machine and versions: PostgreSQL 16.16 and DuckDB 1.3.2, each with its default settings, on Colab's runtime of 2 processors.

## 2. The same SQL, two answers

Some SQL reads differently in the two engines: `/` between integers, the type of an integer average, where `NULL` sorts with `DESC`, a function only one engine has. So a benchmark compares the rows before any time, and changes the SQL until both engines agree.

A toy shop shows each case on rows small enough to work by hand. It has four orders, order 2 a guest's, and six lines; the primary keys are those of Step 1, `order_id` and `(order_id, line)`.

`orders`:

| order_id | customer_id | ordered_on |
|---------:|------------:|------------|
|        1 |          11 | 2025-08-04 |
|        2 |      `NULL` | 2025-08-19 |
|        3 |          12 | 2025-09-02 |
|        4 |          11 | 2025-09-15 |

`order_items`:

| order_id | line | product_id | quantity | price_paid |
|---------:|-----:|-----------:|---------:|-----------:|
|        1 |    1 |        101 |       10 |       0.50 |
|        1 |    2 |        102 |        1 |      24.00 |
|        2 |    1 |        103 |        2 |       3.25 |
|        3 |    1 |        101 |        5 |       0.50 |
|        3 |    2 |        103 |        1 |       3.25 |
|        4 |    1 |        102 |        1 |      24.00 |

Six tries, each run in both engines:

``` sql
-- (1) sum / count
SELECT sum(quantity) / count(*) FROM order_items;
-- (2) avg
SELECT avg(quantity) FROM order_items;
-- (3) cast
SELECT CAST(avg(quantity) AS DECIMAL(8, 2)) FROM order_items;
-- (4) highest id first
SELECT customer_id, count(*) FROM orders
GROUP BY customer_id ORDER BY customer_id DESC;
-- (5) year
SELECT year(ordered_on) FROM orders WHERE order_id = 1;
-- (6) extract
SELECT extract(year FROM ordered_on) FROM orders WHERE order_id = 1;
```

| Try | PostgreSQL | DuckDB |
|----|----|----|
| \(1\) sum / count | 3 | 3.3333333333333335 |
| \(2\) avg | 3.3333333333333333 | 3.3333333333333335 |
| \(3\) cast | 3.33 | 3.33 |
| \(4\) highest id first | `NULL` 1; 12 1; 11 2 | 12 1; 11 2; `NULL` 1 |
| \(5\) year | refused: "function year(date) does not exist" | 2025 |
| \(6\) extract | 2025 | 2025 |

Each line read:

- **(1)** The quantities add up to $10 + 1 + 2 + 5 + 1 + 1 = 20$ over 6 lines. `/` between two integers keeps the whole part in PostgreSQL, $20 / 6$ gives 3, and divides in DuckDB, 3.3333333333333335.
- **(2)** `avg` divides in both, but the types differ: PostgreSQL's average of integers is a `numeric`, a decimal number, here with 16 decimals; DuckDB's is a `DOUBLE`, a binary number. Each is rounded to its own digits, so the last digit differs: 3.3333333333333333 against 3.3333333333333335.
- **(3)** Cast to one decimal type in both, `CAST(... AS DECIMAL(8, 2))`, the two answers are the same rows, 3.33 and 3.33. Rounding alone is not enough: `round(avg(quantity), 2)` prints 3.33 in both, yet PostgreSQL's arrives in Python as a `Decimal` and DuckDB's as a `float`. Python's `==` compares their exact values, and 3.33 has no exact binary form: the `float` lies a little off 3.33, so the two are not equal. A value with an exact binary form compares equal: `Decimal('2.00') == 2.0` is `True`.
- **(4)** With `DESC`, PostgreSQL puts the guest's `NULL` first and DuckDB puts it last. The counts are the same; the order of the rows is not, and a comparison of rows sees it.
- **(5)** `year(d)` is DuckDB's; PostgreSQL has no such function and refuses the question.
- **(6)** `extract(year FROM d)` exists in both and gives 2025 in both.

**The fix for each.** For an average, `avg(quantity)`, or `sum(quantity) * 1.0 / count(*)` so that the division is not between integers; then `CAST(... AS DECIMAL(8, 2))` in both, so that both engines return one type. For the order, say where `NULL` goes: `NULLS FIRST` or `NULLS LAST`. For the year, `extract(year FROM ordered_on)`.

Step 2 of the lab makes the same tries on the shop's ten million lines, and compares the rows of the two engines with Python's `==`:

``` python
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

``` text
average quantity, sum / count  same answer: False
    PostgreSQL: 1   DuckDB: 1.8836084947892417
average quantity, avg          same answer: False
    PostgreSQL: 1.8836084947892418   DuckDB: 1.8836084947892417
average quantity, cast         same answer: True
customers, highest id first    same answer: False
    PostgreSQL: None 283320   DuckDB: 539820 10
```

Three of the four tries differ. The integer division gives PostgreSQL 1, its whole part; the two averages differ in their last digit, a decimal `numeric` against a binary `DOUBLE`; only the cast gives the same rows. The last try's first rows: PostgreSQL's is the guests' `NULL` group, 283,320 orders (Python prints `None`), and DuckDB's is customer 539,820, with 10 orders, its `NULL` group last. A time for any of the three would compare two answers.

**Compare the rows before any time**

A time is worth comparing only once both engines return the same rows. Run the question in both, compare the rows with `==`, and change the SQL until they agree.

## 3. Timing a question

### What the timer holds

A time from Python holds whatever the timer runs. So the timer must run the same work in both engines: the question sent and its rows fetched. The best of three runs is kept, and the run that checked the answer, the first, is kept out of the three. The lab's Setup defines the three functions that do it:

``` python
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

`run_pg` sends the question to the server and fetches its rows with `fetchall()`; `run_duck` asks DuckDB for the rows of `con.sql(sql)` with `.fetchall()`. Both return a list of rows, so each timed call holds the same work: the question answered and every row brought to Python. `best(run, sql)` runs the question three times with Lesson 9's `timeit.repeat`, once a run, and keeps the shortest.

**What `con.sql` alone does.** For a query, DuckDB's `con.sql(sql)` returns a relation and runs nothing until its rows are asked for. Step 3 of the lab shows it:

``` python
sql = QUESTIONS["revenue by month"]
rel = con.sql(sql)                                  # no rows asked for yet
print(type(rel).__name__)
lazy_s = min(timeit.repeat(lambda: con.sql(sql), number=1, repeat=3))
fetched_s = times["revenue by month"][1]
print(f"con.sql alone over 100 times quicker: {fetched_s > 100 * lazy_s}")
```

``` text
DuckDBPyRelation
con.sql alone over 100 times quicker: True
```

The result of `con.sql(sql)` is a `DuckDBPyRelation`, and timing it alone took under a hundredth of the time of the fetched question: it ran no query. A timer around `con.sql(sql)` alone would time DuckDB doing nothing. A statement that changes a table, such as Lesson 15's `CREATE TABLE ... AS`, runs at once.

**A toy timer.** Four runs of one question in each engine, in seconds, the first run the answer check:

| Run        | 1 (the check) |    2 |    3 |    4 |
|------------|--------------:|-----:|-----:|-----:|
| PostgreSQL |          2.41 | 1.62 | 1.58 | 1.66 |
| DuckDB     |          0.31 | 0.12 | 0.12 | 0.13 |

The best of the three timed runs (2 to 4) in each, and their ratio:

$$
\begin{aligned}
\text{PostgreSQL} &= \min(1.62,\ 1.58,\ 1.66) = 1.58\\[6pt]
\text{DuckDB} &= \min(0.12,\ 0.12,\ 0.13) = 0.12\\[6pt]
\frac{1.58}{0.12} &\approx 13.17 \approx 13.2
\end{aligned}
$$

The best runs are 1.58 and 0.12 seconds, and DuckDB's took less time by a ratio of 13.2. The first runs alone would give another ratio:

$$
\frac{2.41}{0.31} \approx 7.77 \approx 7.8
$$

**Why the best.** Other work on the machine (the notebook, the system, a disk read the first time) makes a run take longer than the question needs; such work mostly adds time, so the shortest run is the closest to the question's own time. `timeit`'s documentation gives the same advice, which Lesson 9 followed. **Why a verdict, not the seconds.** The seconds change with the machine, and with the same machine from one session to the next. The lab prints which engine took less time, and whether by over 3 times, not the seconds.

### Four questions, measured

Step 3 of the lab times each of the four questions in both engines, the same way, after Step 2's check:

``` python
times = {}
for name, sql in QUESTIONS.items():
    times[name] = best(run_pg, sql), best(run_duck, sql)
    pg_s, duck_s = times[name]
    print(f"{name:20} faster: {'DuckDB' if duck_s < pg_s else 'PostgreSQL'}")
first_three = [pg_s / duck_s > 3 for pg_s, duck_s in list(times.values())[:3]]
print(f"DuckDB over 3 times faster on the first three: {all(first_three)}")
```

``` text
revenue by month     faster: DuckDB
customers ranked     faster: DuckDB
one product's lines  faster: DuckDB
one order's lines    faster: PostgreSQL
DuckDB over 3 times faster on the first three: True
```

Each line read: for the revenue by month, the customers ranked and one product's lines, DuckDB's best of three was shorter than PostgreSQL's; for one order's lines, PostgreSQL's was. The last line says that on each of the first three questions, PostgreSQL's best was over 3 times DuckDB's. In Step 3 (b) of the lab you compute the ratios yourself and print whether each is over 3.

**What the verdict covers:** this Colab runtime of 2 processors, PostgreSQL 16.16 and DuckDB 1.3.2 with their default settings, these ten million lines, and one client reading. The rows' order is part of the data too: Lesson 15 wrote the files in key order, so each order's lines lie together. Why each engine won its questions is the plans' to say, in section 4.

## 4. Reading a query plan

### A plan, from the leaves up

A **query plan** is the tree of steps an engine chose to answer a question: scans that read the tables, then joins, groupings and sorts, each step passing its rows to the step above it. `EXPLAIN` before a question prints the plan without running the question. To read it, start at the most indented step: it runs first. At a hash join, the side the hash is built from runs first, and the other side's rows then probe the hash. PostgreSQL's `EXPLAIN ANALYZE` runs the question and adds to each step the rows it passed, per loop: a parallel step runs as several loops, one in each process that shares it, so the rows it passed in all are its rows times its loops.

The toy's question, the revenue of each month:

``` sql
SELECT extract(month FROM o.ordered_on) AS month,
       sum(it.quantity * it.price_paid) AS revenue
FROM orders AS o
JOIN order_items AS it ON it.order_id = o.order_id
GROUP BY month
ORDER BY month;
```

PostgreSQL's plan, as Step 4's helper `pg_plan` prints it:

``` text
Sort
  ->  HashAggregate
      ->  Hash Join
          Hash Cond: (it.order_id = o.order_id)
          ->  Seq Scan on order_items it
          ->  Hash
              ->  Seq Scan on orders o
```

Traced from the most indented step up, with the rows each step passes, counted by hand on the toy:

| Step | What it does | Rows it passes |
|----|----|---:|
| `Seq Scan on orders o` | reads every row of `orders` | 4 |
| `Hash` | builds a hash of the orders by `order_id` | 4 |
| `Seq Scan on order_items it` | reads every row of `order_items` | 6 |
| `Hash Join` | each line probes the hash for its order (`Hash Cond`) | 6 |
| `HashAggregate` | groups the joined rows by month, adds each month's revenue | 2 |
| `Sort` | puts the months in order | 2 |

The join passes 6 rows because each of the 6 lines finds its one order; the grouping passes 2, one for August and one for September. The answer:

| month | revenue |
|------:|--------:|
|     8 |   35.50 |
|     9 |   29.75 |

$$
\begin{aligned}
\text{August} &= 10(0.50) + 1(24.00) + 2(3.25) = 5.00 + 24.00 + 6.50 = 35.50\\[6pt]
\text{September} &= 5(0.50) + 1(3.25) + 1(24.00) = 2.50 + 3.25 + 24.00 = 29.75
\end{aligned}
$$

DuckDB's plan of the same question, as Step 4's helper `duck_plan` prints it (its projections left out):

``` text
ORDER_BY
  PERFECT_HASH_GROUP_BY
    HASH_JOIN
      SEQ_SCAN order_items: order_id, quantity, price_paid
      SEQ_SCAN orders: order_id, ordered_on
```

The same shape: two scans, a hash join, a grouping, a sort. DuckDB's scans name the columns they read, and both scans stand at one depth, so this page does not say which of the two runs first.

At ten million lines, Step 4 of the lab defines the two helpers and prints both plans of the revenue by month. `pg_plan` leaves out the plan's `Key:` lines and narrows PostgreSQL's indent from 6 spaces a step to 4, so that a deep plan fits its box:

``` python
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

``` text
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
```

DuckDB's plan has the toy's steps. PostgreSQL's has them too, split among parallel processes: each scans part of `orders_x` into a shared hash, scans part of `items_x` against it and groups its own rows by month (`Partial HashAggregate`), then sorts them; `Gather Merge` gathers their sorted rows, and `Finalize GroupAggregate` adds up each month's partial sums. `Workers Planned: 2` names the workers the planner asked for.

The planner chooses the plan from its statistics about each table, which `ANALYZE` gathers: this is why Step 1 runs `VACUUM ANALYZE` after each load. The same question can get another plan on a table of another size: the toy's scans are not parallel, the shop's are.

**Rows per loop.** Here is that rule on real output. For one product's lines, in Step 4 of the lab, PostgreSQL's scan of `items_x` prints this line:

    ->  Parallel Seq Scan on items_x (actual rows=10560 loops=3)

The scan ran as 3 loops, one in each of the 2 workers and one in the leader, the process that runs the question and scans its part too. It passed 10,560 rows a loop on average (PostgreSQL prints the average, rounded). Its rows times its loops give the lines it passed in all, to rounding: here exactly the question's `count(*)`, the lines of product 17:

$$
10{,}560 \cdot 3 = 31{,}680
$$

### A whole table, or an index

PostgreSQL's whole-table scan, `Seq Scan`, reads a table page after page, whole rows (Lesson 9's row store), every page unless the step above needs no more rows (a `LIMIT`, for one). An **index** is a tree of pages that leads from a key's value to the pages that hold its rows; PostgreSQL builds one for each primary key. An **index scan**, `Index Scan`, walks that tree from the top, a page a level, to the key's first entry, then reads the pages that hold the key's rows. The planner chooses between the two.

**The pages, in symbols.** A whole-table scan that needs every row reads all of the table's $P_t$ pages, and Lesson 9's rule gives $P_t$ for $n$ rows of $c$ columns, values of $w$ bytes and pages of $P$ bytes:

$$
P_t = \left\lceil \frac{n}{\lfloor P/(c\,w) \rfloor} \right\rceil
$$

An index of $L$ levels reads $L$ pages to the key's first entry, more leaf pages when the key has many rows, then up to $r$ table pages for the key's $r$ rows, fewer when rows share a page. For a key whose entries lie on one leaf page:

$$
\text{pages read} \le L + r
$$

Step 4 of the lab counts the pages PostgreSQL read for the two questions of a filter:

``` python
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

``` text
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
```

The pages read, for one product's lines and for one order's: 64,048 and 4.

**One product's lines.** PostgreSQL read 64,048 pages, every page of `items_x`, whole rows, about 157 rows a page:

$$
\frac{10{,}052{,}280}{64{,}048} \approx 156.95
$$

Its plan is a whole-table scan with a filter, split among workers: the shop's indexes are `items_x_pkey` and `orders_x_pkey`, one for each primary key (Lesson 2's key), and none is on `product_id`.

**One order's lines.** PostgreSQL read 4 pages, by `Index Scan using items_x_pkey`. The index of `items_x` has $L = 3$ levels, and order 2,345,678 has $r = 2$ lines, so the rule allows at most $L + r = 3 + 2 = 5$ pages. Both lines lie on one table page, so the scan read $3 + 1 = 4$: the root, one inner page and one leaf of the index, then that table page.

**The last line.** `SELECT * FROM items_x LIMIT 1` read under 100 of the 64,048 pages: the `Limit` above the scan needed one row, and the scan stopped there. (The exact count changes from run to run, so the lab prints a verdict.)

*Figure: One order's lines by the index of `items_x`: 4 pages read, against every page for a whole-table scan.*

The figure draws the index of `items_x` and its table. The red path is order 2,345,678's: the root, one index page, one leaf, one table page, 4 pages read. A whole-table scan reads every page of the bottom row, all 64,048 of them.

**The toy, by the same rule.** On the toy, the same kind of question gets a whole-table scan:

``` sql
SELECT * FROM order_items WHERE order_id = 3;
```

``` text
Seq Scan on order_items
  Filter: (order_id = 3)
```

The toy's `order_items` fits on one page, so the whole table is one page read, and the planner chose to read it whole rather than walk an index to the same page.

### A few columns, and the order of the rows

DuckDB's own tables are stored in row groups (Lesson 10), as Parquet files are, with each column's minimum and maximum kept for each group. DuckDB's scan reads only the columns the question names, and skips the row groups whose minimum and maximum exclude its filter. On rows stored in key order, that finds one key's rows quickly, with no index.

Step 4's DuckDB plans, in the output above, show both. For one product's lines, `SEQ_SCAN items_x: quantity` with `filter: product_id=17`: one column read for the answer and a second for the filter, out of five. For one order's lines, a scan with a filter, `order_id=2345678`, and no index: the table is in key order, so only the row groups whose `order_id` range holds 2,345,678 need reading.

Step 4 of the lab then shuffles the same rows and looks up 100 orders in each table:

``` python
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

``` text
the same lines: True
in key order over 3 times faster: True
ORDER_BY
  SEQ_SCAN items_s: order_id, line, product_id, quantity, price_paid
    filter: order_id=2345678
```

The shuffled table gives the same lines, and its plan is the same, step for step; yet the 100 lookups on the rows in key order took under a third of the time they took on the shuffled rows. The plan does not show the difference; the row groups do. Shuffled, each row group holds order ids from all over the range, so its minimum and maximum exclude almost no order, and the scan reads nearly every row group. The order of the rows is part of the data (Lesson 15): a query without `ORDER BY` promises none, and a file keeps the one it was written in.

**Why the verdicts of section 3.** PostgreSQL's lookup of one order read 4 pages by its index. DuckDB's, with no index, scans every row group whose `order_id` range holds 2,345,678 to find two lines, and returns all five columns (its plan names them). PostgreSQL's other three questions read every page of a table, whole rows, where DuckDB's scans read only the few columns each question names.

## 5. Which system for which job, measured

Choose the engine by the workload's own questions, measured on its data, and say what the measurement did not cover. Here DuckDB answered each question over many rows in under a third of PostgreSQL's time, and PostgreSQL answered one order's lines, a few rows by key, in less time than DuckDB (Step 3). The benchmark read with one client: it says nothing about many clients changing rows at once.

Lesson 1's table, as Lesson 10 left it (its last column, what the other choice would cost, left out here), with a column for what this lesson measured and two rows added:

| The job | Workload | What it cannot afford | System | Measured (Lesson 16) |
|----|----|----|----|----|
| Record each earthquake and correct it | transactional | a change lost or half made | PostgreSQL, module 1 | not measured |
| Find the busiest days of a year | analytical | an answer from incomplete data | DuckDB, this lab and module 2 | not measured |
| Enroll a student in a course section | transactional | the same seat given twice | PostgreSQL, module 1 | not measured |
| Average magnitude by month of a year's earthquakes | analytical | an answer from incomplete data | DuckDB, a column store | not measured |
| Keep a year's earthquakes for questions about one day | analytical | an answer from incomplete data | DuckDB, on a Parquet file in order of time | not measured |
| Show a customer one order's lines | transactional | a slow page for each customer | PostgreSQL, the key's index | faster than DuckDB (Step 3) |
| Revenue by month over every line | analytical | an answer from incomplete data | DuckDB | over 3 times faster (Step 3) |

**What was not measured.** Writes; many clients at once, which Lesson 8's locks and Lesson 10's one writing program give to PostgreSQL by their rules, not by a time; a table larger than the machine's memory; another machine. Each of these needs its own benchmark before a verdict.

A shop can have both: PostgreSQL keeps the orders, and the analysis runs in DuckDB on a copy of the transactional tables, as Lesson 6's star did. Step 1 loaded both engines from the same files, which is such a copy. Exercise 1 of the lab chooses an engine for each of the shop's jobs.

## Three more things

The last cell of Step 4 of the lab, for reading later, adds an index and measures the sizes:

``` python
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

``` text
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
```

1.  **An index serves a question whose rows lie on few pages.** With an index on `product_id` (`CREATE INDEX`, named here only), one product's lines read 788 pages, not all 64,048. The plan first reads the index (`Bitmap Index Scan`), then only the table pages it points to (`Bitmap Heap Scan`). The 31,680 lines of product 17 lie on 758 table pages, since Lesson 15 put each order's copies side by side; the other $788 - 758 = 30$ pages are the index's, its levels and the leaf pages of a key with many rows. The benchmark measured the tables as it defined them, with the primary keys' indexes only; an index is one more choice, and a benchmark states it.
2.  **The sizes of one table.** `items_x` takes 205 MB as a CSV, 28 MB as a Parquet file, 525 MB as PostgreSQL's table and 226 MB more for its primary key's index. PostgreSQL stores each row whole, with a header of its own, and the index beside the table.
3.  **A benchmark kit.** TPC-H fixes the rows, the questions and the rules on which engines are compared, as this lesson did by hand.

## Common errors

1.  **"Time `con.sql(sql)`."** For a query, it returns a relation and runs nothing yet: in Step 3 of the lab it took under a hundredth of the fetched question's time. Fetch the rows, as `run_duck` does with `.fetchall()`.
2.  **"The times differ, so the engines differ."** The answers may be what differs: on the toy, `sum(quantity) / count(*)` gives 3 in PostgreSQL and 3.3333333333333335 in DuckDB. Compare the rows first.
3.  **"One run is enough."** On the toy timer, the first runs alone give a ratio of 7.8; the best of three, 1.58 and 0.12, give 13.2: the first runs, each the longest of its engine, measure more than the question. Keep the first run out, and the best of three.
4.  **"An error is an answer."** `SELECT 1 / 0` is refused in PostgreSQL ("division by zero") and answered in DuckDB (`inf`). A question that fails in one engine has no time to compare: fix the question first.

## A frequent question

**"Is DuckDB always faster?"** No. On these ten million lines it lost the one question that reads a few rows by key: the last line of Step 3's verdicts, one order's lines, went to PostgreSQL, which read 4 pages by its index (Step 4). And nothing here measured many clients writing at once, which is PostgreSQL's job by its rules (Lesson 8's locks); DuckDB lets one program at a time write its database file (Lesson 10).

## Exercises

- In the lab, after its four steps, you have two tasks: *which engine for the shop?* (Exercise 1 of the lab), where the shop's jobs get an engine from Step 3's verdicts, and *a colleague's benchmark* (Exercise 2 of the lab), where a benchmark that misleads is diagnosed.
- In the exercises with solutions, on a small shop, two of them in boxes that run SQL in the page:
  - *Reading plans by hand* (Exercises 1 and 2): a plan to trace, and a library's pages.
  - *The same answer in both engines* (Exercises 3 and 4): PostgreSQL's average and DuckDB's answer, and PostgreSQL's order in DuckDB.
  - *Timing, and what misleads* (Exercises 5 and 6): Ana's runs, and true or false.
  - *Choosing* (Exercise 7): a city's bus cards.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Benchmark** | comparing engines on one workload | the same questions on the same rows, loaded from the same files and checked; the answers compared first; each timed the same way, rows fetched, best of three after a first run; versions, machine and settings stated; the verdict holds for those only |
| **The same SQL, two answers** | before any time | `/` of integers: `7 / 2` is 3 in PostgreSQL, 3.5 in DuckDB; `avg`: `numeric` against `DOUBLE`, cast both, `CAST(... AS DECIMAL(8, 2))`; `DESC`: `NULL` first in PostgreSQL, last in DuckDB, `NULLS FIRST` or `NULLS LAST`; `extract(year FROM d)` in both |
| **Timing a query** | each question, in each engine | `run_pg`, `run_duck`: sent and rows fetched; `con.sql(sql)` alone runs no query; `best(run, sql)`, the shortest of three; a verdict, not the seconds |
| **Query plan, EXPLAIN** | why a question took its time | `EXPLAIN` prints the tree without running; read from the most indented step up, the hash side first; `EXPLAIN ANALYZE`: rows per loop; `BUFFERS`: pages; statistics from `ANALYZE` |
| **Seq Scan, index, Index Scan** | how a table is read | `Seq Scan`: $P_t$ pages, unless the step above needs no more rows; `Index Scan`: $L$ levels, then up to $r$ table pages, at most $L+r$ for a key on one leaf page; DuckDB: the named columns, row groups skipped by their minimum and maximum |
| **Which engine, measured** | choosing for each job | the workload's questions on its data: DuckDB for questions over many rows, PostgreSQL for a few rows by key; many clients changing rows: Lessons 8 and 10, by rules, not by a time |

## Key points

- A fair benchmark runs the same questions on the same rows in each engine, checks first that both give the same answer, and times each the same way, rows fetched, best of three; its verdict holds for that machine, those rows, those questions.
- Read a plan from its most indented step up (at a hash join, the side the hash is built from first): a `Seq Scan` reads every page unless the step above needs no more rows (a `LIMIT`, for one); an `Index Scan` a page a level of the index, then the rows' pages; DuckDB's scan only the columns the question names.
- A benchmark misleads when the engines answer differently (`/` between integers, an average's type, where `NULL` sorts), when the timer holds different work (`con.sql` alone does not run a query), or when one run decides.
- Choose by the workload's questions, measured on its data: DuckDB for questions over many rows; PostgreSQL for a few rows by key, and for many clients changing rows at once, which a benchmark of one client reading does not measure.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Reading plans:** PostgreSQL 16's Using EXPLAIN, and DuckDB 1.3's EXPLAIN: Inspect Query Plans.
- **Loading and indexes:** PostgreSQL 16's Populating a Database, on `COPY` and `ANALYZE` after a load, and DuckDB 1.3's Indexes, on its row groups' minimum and maximum.
- **Fair comparisons:** Raasveldt and others, Fair Benchmarking Considered Difficult (DBTest 2018), the ways a benchmark of databases misleads.

# Lesson 13: Window Functions and Rankings: Every Row Kept

## Learning objectives

By the end of this lesson you will be able to:

- **Write** queries with window functions: (a) an aggregate over `OVER ()` or over a partition, for a group's value beside each row or a share; (b) a ranking with `row_number()`, `rank()` or `dense_rank()`, ordered and partitioned; (c) the top N of each group, the ranked rows made first as a table, then filtered; (d) a running total. *(Apply)*
- **Work out** by hand what a window function returns on a small table: each row's window, the three rankings on tied rows, a running total with tied rows. *(Apply)*
- **Diagnose** a window query that is refused or wrong: a window function in `WHERE`; `LIMIT N` taken for the top N of each group; a ranking with no `ORDER BY` or no `PARTITION BY`; `row_number()` over tied rows with no tiebreaker; a rank changed by a `WHERE`; a `NULL` ranked as a value; pandas' default `rank` taken for `rank()`. *(Analyze)*
- **Choose**, for a ranking question, the partition, the order with its tiebreaker and the function, by what a tie must do (at most N rows, everyone tied, the N best values), and say what the answer does with ties. *(Evaluate)*

> **Where this sits:** the fifth lesson of Module 2. Lesson 12 made one row for each group; this lesson keeps every row and ranks rows inside their groups. Lesson 14 goes on with windows: the part of a window a function runs over, written out, and the moving average.

> **Practice:** Lab --- Window functions and rankings · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters and sections 1, 2, 3 and 5, with the lab's Setup and Steps 1 and 2. For afterwards: section 4, **Four more things**, the common errors and the frequent question; the lab's Steps 3, 4 and 5 and its two exercises; and the exercise page.

Lesson 12 made one row for each group, and its numbers left behind the rows they came from; this lesson puts a group's numbers beside each of its rows, and numbers the rows inside their group.

## Why this matters

**"The three strongest earthquakes of each month."** Ask it of the course's earthquake catalog. `GROUP BY month` with `max(mag)` gives one row for each month: a magnitude with no earthquake attached, and no second or third. `ORDER BY mag DESC LIMIT 3` gives three rows, all of January 2020. The question needs every row kept, each with its place within its month: a window function.

And "three" is not settled. Step 3 of the lab keeps "the three strongest of each month" with three functions and gets 39, 40 and 41 rows: three queries, none with an error, since earthquakes of one month tie in magnitude. Which rows did the question ask for? Four questions for this lesson: which rows a function sees for each row, in which order, what a tie does, and when the function runs.

## 1. Every row kept

### A value for each row

To follow each query by hand, a toy catalog: nine invented earthquakes in three months, `quakes(id, day, month, mag, felt)`. The `id` follows the order of time; `felt` is the number of reports from people who felt it, `NULL` when there is no report.

|  id | day        | month   | mag | felt |
|----:|------------|---------|----:|-----:|
|   1 | 2020-01-06 | 2020-01 | 5.2 |  460 |
|   2 | 2020-01-07 | 2020-01 | 6.4 | 1600 |
|   3 | 2020-01-07 | 2020-01 | 5.6 | NULL |
|   4 | 2020-01-11 | 2020-01 | 5.6 |  150 |
|   5 | 2020-01-20 | 2020-01 | 4.9 |   30 |
|   6 | 2020-02-04 | 2020-02 | 5.0 |   80 |
|   7 | 2020-02-04 | 2020-02 | 4.4 | NULL |
|   8 | 2020-02-25 | 2020-02 | 5.0 |   45 |
|   9 | 2020-03-10 | 2020-03 | 4.8 | NULL |

Earthquakes 3 and 4 tie in `mag`, and so do 6 and 8; 2 and 3 share a day, and so do 6 and 7.

How many earthquakes are there, and what is the largest magnitude? Lesson 12 answers with one row:

``` sql
SELECT count(*), max(mag)
FROM quakes
```

| count(\*) | max(mag) |
|----------:|---------:|
|         9 |      6.4 |

Write the same two aggregates with `OVER ()` after each, and every row stays:

``` sql
SELECT id, mag,
       count(*) OVER () AS events,
       max(mag) OVER () AS largest
FROM quakes
ORDER BY id
```

|  id | mag | events | largest |
|----:|----:|-------:|--------:|
|   1 | 5.2 |      9 |     6.4 |
|   2 | 6.4 |      9 |     6.4 |
|   3 | 5.6 |      9 |     6.4 |
|   4 | 5.6 |      9 |     6.4 |
|   5 | 4.9 |      9 |     6.4 |
|   6 | 5.0 |      9 |     6.4 |
|   7 | 4.4 |      9 |     6.4 |
|   8 | 5.0 |      9 |     6.4 |
|   9 | 4.8 |      9 |     6.4 |

9 rows came in and 9 came out, each with the same two values, 9 and 6.4; the grouped query gave 1 row. `f(...) OVER (...)` is a **window function**: for each row it computes a value from the rows of that row's **window**, and the result keeps every row, where `GROUP BY` gives one row for each group. `OVER ()` names no partition, so each row's window is every row that reaches the function. `count`, `sum`, `avg`, `min` and `max` can each be written over a window, and with no `ORDER BY` in it they take all its rows.

The general form has two parts inside the parentheses, both optional, the partition first:

``` sql
f(...) OVER (PARTITION BY c1, c2, ... ORDER BY d1, d2, ...)
```

`PARTITION BY` says which rows make each row's window (the rest of this section); `ORDER BY` orders them for the function (sections 2 and 4).

On the catalog, Step 1 of the lab puts each month beside the catalog's total. `months` is made first with `GROUP BY`, as in Lesson 12, one row for each month; the cell also makes `days`, one row for each day, for section 4:

``` python
con.sql("""
    CREATE TABLE months AS
    SELECT month, count(*) AS events
    FROM quakes
    GROUP BY month""")
con.sql("""
    CREATE TABLE days AS
    SELECT day, month, count(*) AS events
    FROM quakes
    GROUP BY day, month""")
shares = con.sql("""
    SELECT month, events,
           sum(events) OVER () AS total,
           round(100 * events / sum(events) OVER (), 1) AS pct
    FROM months
    ORDER BY month""").fetchall()
print("month    events  total   pct")
for month, events, total, pct in shares:
    print(f"{month} {events:7,} {total:6,} {pct:5.1f}")
```

``` text
month    events  total   pct
2019-12     115  7,088   1.6
2020-01   2,215  7,088  31.3
2020-02     810  7,088  11.4
2020-03     622  7,088   8.8
2020-04     533  7,088   7.5
2020-05     541  7,088   7.6
2020-06     461  7,088   6.5
2020-07     521  7,088   7.4
2020-08     292  7,088   4.1
2020-09     272  7,088   3.8
2020-10     243  7,088   3.4
2020-11     188  7,088   2.7
2020-12     275  7,088   3.9
```

`sum(events) OVER ()` adds the 13 months' counts, 7,088, and puts that total on every row; `pct` divides each month's count by it, so each row holds its share of the catalog: January 2020 has 31.3% of the earthquakes, the most of any month. The pattern for a share is `round(100 * x / sum(x) OVER (...), 1)`.

### PARTITION BY: each row's own group

With `PARTITION BY`, a row's window is its **partition**: the rows with the same values in the columns named. With no `ORDER BY` in the window, an aggregate over it gives each row its group's value beside its own. Each month's count and largest magnitude, on the toy:

``` sql
SELECT id, month, mag,
       count(*) OVER (PARTITION BY month) AS month_events,
       max(mag) OVER (PARTITION BY month) AS month_max
FROM quakes
ORDER BY id
```

|  id | month   | mag | month_events | month_max |
|----:|---------|----:|-------------:|----------:|
|   1 | 2020-01 | 5.2 |            5 |       6.4 |
|   2 | 2020-01 | 6.4 |            5 |       6.4 |
|   3 | 2020-01 | 5.6 |            5 |       6.4 |
|   4 | 2020-01 | 5.6 |            5 |       6.4 |
|   5 | 2020-01 | 4.9 |            5 |       6.4 |
|   6 | 2020-02 | 5.0 |            3 |       5.0 |
|   7 | 2020-02 | 4.4 |            3 |       5.0 |
|   8 | 2020-02 | 5.0 |            3 |       5.0 |
|   9 | 2020-03 | 4.8 |            1 |       4.8 |

Earthquake 1's window is the five rows of January: five rows, the largest 6.4. Earthquake 7's is February's three rows, the largest 5.0. Compare `GROUP BY month`:

``` sql
SELECT month, count(*), max(mag)
FROM quakes
GROUP BY month
ORDER BY month
```

| month   | count(\*) | max(mag) |
|---------|----------:|---------:|
| 2020-01 |         5 |      6.4 |
| 2020-02 |         3 |      5.0 |
| 2020-03 |         1 |      4.8 |

The same numbers: the window repeats each on its group's rows, where `GROUP BY` gives one row for each group.

With its group's value beside it, a row can be compared with its group. How far below its month's largest is each earthquake?

``` sql
SELECT id,
       round(max(mag) OVER (PARTITION BY month) - mag, 1) AS below
FROM quakes
ORDER BY id
```

|  id | below |
|----:|------:|
|   1 |   1.2 |
|   2 |   0.0 |
|   3 |   0.8 |
|   4 |   0.8 |
|   5 |   1.5 |
|   6 |   0.0 |
|   7 |   0.6 |
|   8 |   0.0 |
|   9 |   0.0 |

Earthquake 1 is $6.4 - 5.2 = 1.2$ below January's largest, earthquake 7 is $5.0 - 4.4 = 0.6$ below February's. `below` is 0 for a month's largest, on two rows in February, where 6 and 8 share it. The `round(..., 1)` keeps one decimal, as the magnitudes have. A share within the group is `x / sum(x) OVER (PARTITION BY c)`, the window of section 1's `pct` with a partition.

`NULL`s in the partition's column gather in one partition, as they make one group with `GROUP BY` (the `NULL` group of Lesson 12). The small shop of the exercise page has two products with no category yet; over `PARTITION BY category` the two are one partition of 2 rows.

## 2. Rankings

### row_number, rank, dense_rank

`ORDER BY` inside `OVER` orders each window's rows for the function, and rows equal in all its columns are **tied**. Three functions number the rows in that order, and differ in what they do with tied rows: `row_number()` numbers the rows 1, 2, 3, ..., tied or not; `rank()` gives tied rows the same number and skips after them (1, 2, 2, 4); `dense_rank()` gives them the same number and skips none (1, 2, 2, 3). These three are the **ranking functions**. On the toy, strongest first:

``` sql
SELECT id, mag,
       row_number() OVER (ORDER BY mag DESC, id) AS rn,
       rank() OVER (ORDER BY mag DESC) AS rk,
       dense_rank() OVER (ORDER BY mag DESC) AS dr
FROM quakes
ORDER BY rn
```

|  id | mag |  rn |  rk |  dr |
|----:|----:|----:|----:|----:|
|   2 | 6.4 |   1 |   1 |   1 |
|   3 | 5.6 |   2 |   2 |   2 |
|   4 | 5.6 |   3 |   2 |   2 |
|   1 | 5.2 |   4 |   4 |   3 |
|   6 | 5.0 |   5 |   5 |   4 |
|   8 | 5.0 |   6 |   5 |   4 |
|   5 | 4.9 |   7 |   7 |   5 |
|   9 | 4.8 |   8 |   8 |   6 |
|   7 | 4.4 |   9 |   9 |   7 |

`rn` has `ORDER BY mag DESC, id` in its window: the `id` decides between tied rows, and the next section says why it is there. A row's rank is 1 plus the number of rows of its window before it in the window's order; tied rows have the same rows before them, so they share a rank:

$$
\operatorname{rank}(r) = 1 + \#\{s : s \text{ before } r\}
$$

A row's dense rank is 1 plus the number of different values before it. Trace the two ties. Earthquakes 3 and 4, at 5.6, have one row before them, earthquake 2, so both have rank $1 + 1 = 2$; one value is before them, so both have dense rank 2. Earthquake 1, at 5.2, has three rows before it (2, 3 and 4), so its rank is $1 + 3 = 4$: `rank()` skips 3. Those three rows hold two different values, 6.4 and 5.6, so its dense rank is $1 + 2 = 3$. Earthquakes 6 and 8, at 5.0, have four rows before them, rank 5, and three values, dense rank 4. `row_number()` gives the tied 3 and 4 the numbers 2 and 3, one each.

With `PARTITION BY`, each partition is ranked on its own and starts again at 1. By month:

``` sql
SELECT month, id, mag,
       row_number() OVER (PARTITION BY month ORDER BY mag DESC, id) AS rn,
       rank() OVER (PARTITION BY month ORDER BY mag DESC) AS rk,
       dense_rank() OVER (PARTITION BY month ORDER BY mag DESC) AS dr
FROM quakes
ORDER BY month, rn
```

| month   |  id | mag |  rn |  rk |  dr |
|---------|----:|----:|----:|----:|----:|
| 2020-01 |   2 | 6.4 |   1 |   1 |   1 |
| 2020-01 |   3 | 5.6 |   2 |   2 |   2 |
| 2020-01 |   4 | 5.6 |   3 |   2 |   2 |
| 2020-01 |   1 | 5.2 |   4 |   4 |   3 |
| 2020-01 |   5 | 4.9 |   5 |   5 |   4 |
| 2020-02 |   6 | 5.0 |   1 |   1 |   1 |
| 2020-02 |   8 | 5.0 |   2 |   1 |   1 |
| 2020-02 |   7 | 4.4 |   3 |   3 |   2 |
| 2020-03 |   9 | 4.8 |   1 |   1 |   1 |

February's two earthquakes at 5.0 tie for its first place: both have rank 1, and earthquake 7 has rank 3, with two rows before it, and dense rank 2. March has one row, numbered 1 by all three.

*Figure: The toy ranked by month: one window for each month, each from its largest magnitude down, with each row's `rn`, `rk` and `dr`. The shaded rows are tied: `rank()` and `dense_rank()` give them one number, `row_number()` two.*

Read the figure one month at a time: each month is a window of its own, and the numbering starts again at 1 in each. Where the rows are shaded, the three columns part: `rn` goes on counting, `rk` and `dr` repeat; below a tie, `rk` skips (January's 4 after two 2s, February's 3 after two 1s) and `dr` does not.

A `NULL` in the window's order is ranked too, not left out: DuckDB puts it last (Four more things shows it on the toy's `felt`).

The window's `ORDER BY` orders the rows for the function only. An ordered result needs the query's own `ORDER BY`, and each query above ends with one: one result cannot follow the orders of two windows.

On the catalog, Step 2 of the lab ranks the earthquakes by magnitude, with `time, id` to decide between tied rows for `row_number()`:

``` python
strongest = con.sql("""
    SELECT time, mag,
           row_number() OVER (ORDER BY mag DESC, time, id) AS rn,
           rank() OVER (ORDER BY mag DESC) AS rk,
           dense_rank() OVER (ORDER BY mag DESC) AS dr
    FROM quakes
    ORDER BY rn
    LIMIT 10""").fetchall()
print("time                 mag  rn  rk  dr")
for time, mag, rn, rk, dr in strongest:
    print(f"{time}  {mag:.1f} {rn:3} {rk:3} {dr:3}")
```

``` text
time                 mag  rn  rk  dr
2020-01-07 04:24:27  6.4   1   1   1
2020-01-11 08:54:45  5.9   2   2   2
2020-01-06 06:32:18  5.8   3   3   3
2020-01-07 04:34:01  5.6   4   4   4
2020-01-07 07:18:43  5.6   5   4   4
2020-05-02 07:13:18  5.4   6   6   5
2020-07-03 16:49:45  5.3   7   7   6
2020-01-10 18:26:25  5.2   8   8   7
2020-01-11 08:56:22  5.2   9   8   7
2020-01-15 11:36:23  5.2  10   8   7
```

The two earthquakes at 5.6 share rank 4 and dense rank 4; the next one has rank 6 and dense rank 5. The three at 5.2 share rank 8, with seven rows before them, and dense rank 7. The `LIMIT 10` cuts after every row of the catalog has its numbers, so these are places among all 7,088 earthquakes, of which the cell shows the first ten.

### Tied rows need a tiebreaker

Among tied rows, the query does not say which one `row_number()` numbers first. On the toy, number the rows with no `id` in the window:

``` sql
SELECT id, mag,
       row_number() OVER (ORDER BY mag DESC) AS rn
FROM quakes
ORDER BY rn
```

Which earthquake gets 2: 3 or 4? Both are at 5.6, and nothing in the query chooses. Store the same rows in the reverse order:

``` sql
CREATE TABLE reversed AS SELECT * FROM quakes ORDER BY id DESC
```

and run the same query on `reversed`. On `quakes`, DuckDB 1.3.2 gave 2 to earthquake 3; on `reversed`, to earthquake 4. Same rows, same query, two answers, and both follow the query. Lesson 1 met the same thing as a tie at a `LIMIT`.

A **tiebreaker** settles it: more columns in the window's `ORDER BY`, ending in a key, so that no two rows are tied. With `ORDER BY mag DESC, id`, both tables give the `rn` of section 2's first table: earthquake 3 is 2, earthquake 4 is 3, whatever the order the rows are stored in.

`rank()` and `dense_rank()` need no tiebreaker: tied rows get one number, so there is nothing to choose. In the lab the tiebreaker is `time, id`, since `time` alone is no key there: some earthquakes share a time (Step 2 of the lab).

**The query does not say which**

Among tied rows, which one `row_number()` numbers first is not settled by the query: the same query numbered the toy's tied rows differently when the rows were stored in another order. A tiebreaker ending in a key makes `row_number()` one answer.

## 3. After the rows are chosen

### After WHERE, before ORDER BY

A window function is computed with `SELECT`. In Lesson 12's six steps it is the fifth:

1.  `FROM` reads the table;
2.  `WHERE` keeps the rows for which its condition is true;
3.  `GROUP BY` makes the groups of the rows kept;
4.  `HAVING` keeps the groups for which its condition is true;
5.  `SELECT` computes each column shown, the window functions among them;
6.  `ORDER BY` sorts the rows, and `LIMIT` cuts them.

So a window function runs after `WHERE`, `GROUP BY` and `HAVING`, and before the query's `ORDER BY` and `LIMIT`. Two things follow.

**`WHERE` cannot hold one.** When `WHERE` runs, no window function has been computed yet. Ask for the two strongest that way:

``` sql
SELECT id, mag
FROM quakes
WHERE rank() OVER (ORDER BY mag DESC) <= 2
```

DuckDB refuses it: "Binder Error: WHERE clause cannot contain window functions!" `HAVING` is refused the same way.

**A `WHERE` changes what each window holds.** The function sees only the rows `WHERE` kept, so a rank is a place among them. Two questions, both about February and March. "Rank the earthquakes from February on":

``` sql
SELECT id, mag,
       rank() OVER (ORDER BY mag DESC) AS rk
FROM quakes
WHERE month >= '2020-02'
ORDER BY rk, id
```

|  id | mag |  rk |
|----:|----:|----:|
|   6 | 5.0 |   1 |
|   8 | 5.0 |   1 |
|   9 | 4.8 |   3 |
|   7 | 4.4 |   4 |

"The catalog's ranks, shown from February on": rank every row first, into a table, then keep the rows:

``` sql
CREATE TABLE ranked_all AS
SELECT id, month, mag,
       rank() OVER (ORDER BY mag DESC) AS rk
FROM quakes
```

``` sql
SELECT id, mag, rk
FROM ranked_all
WHERE month >= '2020-02'
ORDER BY rk, id
```

|  id | mag |  rk |
|----:|----:|----:|
|   6 | 5.0 |   5 |
|   8 | 5.0 |   5 |
|   9 | 4.8 |   8 |
|   7 | 4.4 |   9 |

Earthquake 6 is first among the four rows kept, and fifth in the catalog, behind the four January rows above 5.0. Both queries are right; they answer two questions. To filter on a window function's value, make it a column of a table first, then `WHERE` on that table. Lesson 14 writes the table and its filter as one statement.

`LIMIT` comes after too: it cuts the result once every row has its value, as in Step 2's cell above.

### The top N of each group

The two strongest earthquakes of each month. `LIMIT` cuts the whole result, not each group:

``` sql
SELECT id, month, mag
FROM quakes
ORDER BY mag DESC, id
LIMIT 2
```

|  id | month   | mag |
|----:|---------|----:|
|   2 | 2020-01 | 6.4 |
|   3 | 2020-01 | 5.6 |

Both of January: the two strongest of the whole result. For the top N of each group, number each partition's rows, best first, into a table; then keep those numbered N or less. One table holds the three numberings:

``` sql
CREATE TABLE ranked AS
SELECT id, month, mag,
       row_number() OVER (PARTITION BY month ORDER BY mag DESC, id) AS rn,
       rank() OVER (PARTITION BY month ORDER BY mag DESC) AS rk,
       dense_rank() OVER (PARTITION BY month ORDER BY mag DESC) AS dr
FROM quakes
```

Its rows and numbers are section 2's table by month. Keep `rn <= 2`:

``` sql
SELECT month, id, mag
FROM ranked
WHERE rn <= 2
ORDER BY month, mag DESC, id
```

| month   |  id | mag |
|---------|----:|----:|
| 2020-01 |   2 | 6.4 |
| 2020-01 |   3 | 5.6 |
| 2020-02 |   6 | 5.0 |
| 2020-02 |   8 | 5.0 |
| 2020-03 |   9 | 4.8 |

With `WHERE rk <= 2` in its place:

| month   |  id | mag |
|---------|----:|----:|
| 2020-01 |   2 | 6.4 |
| 2020-01 |   3 | 5.6 |
| 2020-01 |   4 | 5.6 |
| 2020-02 |   6 | 5.0 |
| 2020-02 |   8 | 5.0 |
| 2020-03 |   9 | 4.8 |

and with `WHERE dr <= 2`:

| month   |  id | mag |
|---------|----:|----:|
| 2020-01 |   2 | 6.4 |
| 2020-01 |   3 | 5.6 |
| 2020-01 |   4 | 5.6 |
| 2020-02 |   6 | 5.0 |
| 2020-02 |   8 | 5.0 |
| 2020-02 |   7 | 4.4 |
| 2020-03 |   9 | 4.8 |

5 rows, 6, 7: the function decides what a tie does. Read why, month by month:

- **January ties at the second place.** Earthquakes 3 and 4 are both at 5.6. `rn` numbers them 2 and 3, so `rn <= 2` keeps 3, chosen by the tiebreaker, and leaves out 4. `rk` and `dr` give both a 2, so both are kept.
- **February ties at the first place.** Earthquakes 6 and 8 are both at 5.0, and all three functions keep both. Earthquake 7 has rank 3, so `rk <= 2` leaves it out, but dense rank 2, so `dr <= 2` keeps it.
- **March has one row,** and all three keep it: a group with fewer than N rows gives all it has.

So `row_number()` keeps at most N rows of a group, choosing among tied rows by its tiebreaker; `rank()` keeps every row tied with the N-th, so possibly more than N; `dense_rank()` keeps the rows with the N best values.

On the catalog, Step 3 of the lab makes the same table by month and counts the rows of the three strongest of each month:

``` python
con.sql("""
    CREATE TABLE ranked AS
    SELECT id, month, time, mag,
           row_number() OVER (PARTITION BY month
                              ORDER BY mag DESC, time, id) AS rn,
           rank() OVER (PARTITION BY month ORDER BY mag DESC) AS rk,
           dense_rank() OVER (PARTITION BY month ORDER BY mag DESC) AS dr
    FROM quakes""")
for column in ["rn", "rk", "dr"]:
    n = con.sql(f"""
        SELECT count(*)
        FROM ranked
        WHERE {column} <= 3""").fetchone()[0]
    print(f"{column} <= 3: {n} rows")
```

``` text
rn <= 3: 39 rows
rk <= 3: 40 rows
dr <= 3: 41 rows
```

These are the opening's three counts. `rn <= 3` gives 39 rows, three for each of the 13 months; `rk <= 3` keeps one row more, tied with a month's third; `dr <= 3` keeps the rows at each month's three largest magnitudes, two more than `rn`.

## 4. Running totals

An aggregate with `ORDER BY` in its window runs over a part of the window: its rows from the first up to the current row, and the rows tied with it. `sum(x) OVER (ORDER BY d)` is a **running total**, `count(*) OVER (ORDER BY d)` a running count. On the toy, by day:

``` sql
SELECT id, day,
       count(*) OVER (ORDER BY day) AS so_far,
       count(*) OVER (ORDER BY day, id) AS one_by_one,
       count(*) OVER (PARTITION BY month ORDER BY day) AS in_month
FROM quakes
ORDER BY id
```

|  id | day        | so_far | one_by_one | in_month |
|----:|------------|-------:|-----------:|---------:|
|   1 | 2020-01-06 |      1 |          1 |        1 |
|   2 | 2020-01-07 |      3 |          2 |        3 |
|   3 | 2020-01-07 |      3 |          3 |        3 |
|   4 | 2020-01-11 |      4 |          4 |        4 |
|   5 | 2020-01-20 |      5 |          5 |        5 |
|   6 | 2020-02-04 |      7 |          6 |        2 |
|   7 | 2020-02-04 |      7 |          7 |        2 |
|   8 | 2020-02-25 |      8 |          8 |        3 |
|   9 | 2020-03-10 |      9 |          9 |        1 |

In words, a running total on row $r$ adds the values of the rows not after $r$ in the window's order, the rows tied with $r$ included:

$$
\sum_{s \text{ not after } r} x_s
$$

`count(*)` adds 1 for each such row. Earthquakes 2 and 3 share 2020-01-07: neither is after the other, so both count earthquakes 1, 2 and 3, and both show 3, the day's last count. Tied rows show the same value, that of the last of them. With a tiebreaker, `ORDER BY day, id`, no two rows tie and `one_by_one` counts row by row: 2, then 3. With `PARTITION BY month ORDER BY day`, `in_month` starts again in each month: February's 6 and 7 share a day and both show 2. `sum(x)` in the place of `count(*)` adds the column `x`.

With no `ORDER BY` in the window, the aggregate runs over the whole window, as in section 1: `count(*) OVER (PARTITION BY month)` gave every January row 5.

On the catalog, Step 4 of the lab asks by which day half of the catalog's earthquakes had happened. `days` has one row for each day, so no rows tie in `ORDER BY day`:

``` python
con.sql("""
    CREATE TABLE running AS
    SELECT day, events,
           sum(events) OVER (ORDER BY day) AS so_far
    FROM days""")
first_days = con.sql("""
    SELECT day, events, so_far
    FROM running
    ORDER BY day
    LIMIT 4""").fetchall()
for day, events, so_far in first_days:
    print(f"{day} {events:4} {so_far:6,}")
total = con.sql("SELECT sum(events) FROM days").fetchone()[0]
day, so_far = con.sql(f"""
    SELECT day, so_far
    FROM running
    WHERE so_far >= {total} / 2
    ORDER BY day
    LIMIT 1""").fetchone()
print(f"half of the {total:,} by {day}: {so_far:,}")
```

``` text
2019-12-28   35     35
2019-12-29   33     68
2019-12-30   11     79
2019-12-31   36    115
half of the 7,088 by 2020-03-21: 3,558
```

Each day's `so_far` is the day before's plus the day's events: $35 + 33 = 68$, $68 + 11 = 79$, $79 + 36 = 115$, December's 115 of Step 1. The running total is a column of `running`, so a `WHERE` can test it: the first day whose total reaches half of 7,088 is 2020-03-21, with 3,558 earthquakes by its end.

## 5. Choosing a ranking

A ranking question needs three decisions: the partition, the order with its tiebreaker, and what a tie must do, which chooses the function. Then the answer says what it did with ties. Four questions on the toy:

| Question | Partition | Order, tiebreaker | Function, filter | What a tie does |
|----|----|----|----|----|
| \(1\) "Two lines for each month, its strongest" | `month` | `mag DESC, id` | `row_number()`, `rn <= 2` | of January's tied pair, the earlier is listed, the other left out |
| \(2\) "Every earthquake at least as strong as its month's second" | `month` | `mag DESC` | `rank()`, `rk <= 2` | every tied row is in |
| \(3\) "The earthquakes at each month's two largest magnitudes" | `month` | `mag DESC` | `dense_rank()`, `dr <= 2` | a tie uses up no place |
| \(4\) "Each earthquake's place in the catalog" | none | `mag DESC` | `rank()`, no filter | tied rows share a place |

Question (1) gives section 3's five rows, earthquakes 2 and 3; 6 and 8; 9. Earthquake 4 is as strong as 3 and is left out, so the list says so: "two lines a month; earthquake 4 ties with 3 at 5.6". Question (2) gives the six rows of `rk <= 2`: 2, 3 and 4; 6 and 8; 9. Question (3) gives the seven rows of `dr <= 2`: 2, 3 and 4; 6, 8 and 7; 9. Question (4) gives section 2's first table's `rk` for each earthquake, ranked with no partition: 2 is 1, 3 and 4 are 2, 1 is 4, 6 and 8 are 5, 5 is 7, 9 is 8, 7 is 9.

The same rows answer the four questions differently: the question, not the data, decides what a tie does. Exercise 1 of the lab asks it on the catalog.

## Four more things

The third shows on the toy the rule section 2 states, which Exercise 2 of the lab and Exercise 8 of the exercise page use; no query these pages ask of you uses (1), (2) or (4).

1.  **`QUALIFY`.** DuckDB's `QUALIFY` filters on a window function in the same query, as `HAVING` does on an aggregate:

    ``` sql
    SELECT month, id, mag
    FROM quakes
    QUALIFY rank() OVER (PARTITION BY month ORDER BY mag DESC) <= 2
    ```

    returns the six rows of section 3's `rk <= 2`:

    | month   |  id | mag |
    |---------|----:|----:|
    | 2020-01 |   2 | 6.4 |
    | 2020-01 |   3 | 5.6 |
    | 2020-01 |   4 | 5.6 |
    | 2020-02 |   6 | 5.0 |
    | 2020-02 |   8 | 5.0 |
    | 2020-03 |   9 | 4.8 |

    These pages make the table first.

2.  **A window function over groups.** It runs after `GROUP BY`, so it can rank the groups:

    ``` sql
    SELECT month, count(*) AS events,
           rank() OVER (ORDER BY count(*) DESC) AS rk
    FROM quakes
    GROUP BY month
    ```

    | month   | events |  rk |
    |---------|-------:|----:|
    | 2020-01 |      5 |   1 |
    | 2020-02 |      3 |   2 |
    | 2020-03 |      1 |   3 |

    These pages make the summary first, as a table, and rank its rows.

3.  **A `NULL` in the window's order** is ranked, not left out. DuckDB puts the `NULL`s last, ascending or descending, and they tie with each other:

    ``` sql
    SELECT id, felt,
           rank() OVER (ORDER BY felt DESC) AS rk
    FROM quakes
    ORDER BY rk, id
    ```

    |  id | felt |  rk |
    |----:|-----:|----:|
    |   2 | 1600 |   1 |
    |   1 |  460 |   2 |
    |   4 |  150 |   3 |
    |   6 |   80 |   4 |
    |   8 |   45 |   5 |
    |   5 |   30 |   6 |
    |   3 | NULL |   7 |
    |   7 | NULL |   7 |
    |   9 | NULL |   7 |

    The three earthquakes with no report share rank 7. `NULLS FIRST` after `DESC` puts them first.

4.  **The frame.** The part of its window an ordered aggregate runs over (section 4) is its **frame**. Lesson 14 writes it out (`ROWS BETWEEN ...`).

## Common errors

1.  **"A window function can go in `WHERE`."** DuckDB refuses it: "Binder Error: WHERE clause cannot contain window functions!" `WHERE` runs before the window functions are computed. Make the ranked rows a table first, then filter it with `WHERE`.
2.  **"`LIMIT 2` gives each month's two strongest."** It gives the two strongest of the whole result: on the toy, earthquakes 2 and 3, both of January. Number each month's rows into a table, then keep `rn <= 2`.
3.  **"`rank()` needs no `ORDER BY`."** `rank() OVER (PARTITION BY month)` is accepted, and gives every row 1: with no order, all the rows of a partition tie. Write the order, `rank() OVER (PARTITION BY month ORDER BY mag DESC)`.
4.  **"`rn <= 2` gives the two strongest."** Among tied rows it keeps the one its order puts first, and with no tiebreaker the query does not say which: on the toy, earthquake 3 on `quakes` and earthquake 4 on `reversed`. Add a tiebreaker ending in a key, and say in the answer which tied row was left out; or use `rank()` to keep them all.

## A frequent question

**"Why not pandas' `rank`?"** It can rank, with the right method. Read the toy's `quakes` into a DataFrame with `.df()` (Lesson 10), in `id` order. On a column with no missing value, as `mag`, `df.groupby("month")["mag"].rank(ascending=False, method="first")` numbers as `row_number()` does, the tied rows in the DataFrame's order; `method="min"` ranks as `rank()`, and `method="dense"` as `dense_rank()`. The default, `method="average"`, gives tied rows the average of their places, which `rank()` does not. With no `method`, on the toy:

|  id | `method="average"` |
|----:|-------------------:|
|   1 |                4.0 |
|   2 |                1.0 |
|   3 |                2.5 |
|   4 |                2.5 |
|   5 |                5.0 |
|   6 |                1.5 |
|   7 |                3.0 |
|   8 |                1.5 |
|   9 |                1.0 |

January's tied pair, 3 and 4, has places 2 and 3, and each gets $(2 + 3) / 2 = 2.5$; February's, 6 and 8, places 1 and 2, gets 1.5. Keep the rows with a rank of 2 or less: `method="first"` keeps 5 rows, `"min"` 6, `"dense"` 7, as `rn`, `rk` and `dr` do in section 3, and the default keeps 4, since January's pair at 2.5 is out. The other two calls of this lesson have their pandas forms too: `df.groupby("month")["mag"].transform("max")` is `max(mag) OVER (PARTITION BY month)`, and `cumsum()` is a running total row by row, in the DataFrame's order. All of this is pandas 2.2.3. Use SQL where the tables are, and pandas on a result in memory; either way, name the method. Step 5 of the lab does it on the catalog.

## Exercises

- In the lab, after its five steps, you have two tasks: *three a month, for two readers* (Exercise 1 of the lab), where two readers want different things of a tie, and *the most felt earthquake of each day* (Exercise 2 of the lab), where most rows have no felt report.
- In the exercises with solutions, on a small shop, some in boxes that run SQL in the page:
  - *Windows, and rankings by hand* (Exercises 1 and 2): each product beside its category, and three rankings by hand.
  - *Rankings and the top N* (Exercises 3 and 4): places within a category, and the two best sellers of each category.
  - *Running totals, and what goes wrong* (Exercises 5 and 6): units so far, and queries that are refused or wrong.
  - *Judging and choosing* (Exercises 7 and 8): true or false, and a ranking to choose for a question.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Window function, window** | a value from other rows beside each row, every row kept | `f(...) OVER ()`: the window is every row that reaches the function; `count`, `sum`, `avg`, `min`, `max` take all its rows when it has no `ORDER BY` |
| **Partition** | a group's count, total or largest beside each of its rows; a share | `OVER (PARTITION BY c)`: the rows with the same `c`, `NULL`s together; `x / sum(x) OVER (PARTITION BY c)` |
| **Ranking functions, tied rows, tiebreaker** | numbering rows in an order | `row_number()` 1, 2, 3; `rank()` 1, 2, 2, 4; `dense_rank()` 1, 2, 2, 3; `ORDER BY mag DESC, id`: a tiebreaker ending in a key; a `NULL` ranked last in DuckDB |
| **Where a window function runs** | a filter on a rank | after `WHERE`, `GROUP BY`, `HAVING`; before `ORDER BY`, `LIMIT`; `CREATE TABLE ranked AS ...`, then `WHERE rk <= 3` |
| **The top N of each group** | the N best of each month | `rn <= N` at most N rows; `rk <= N` every row tied with the N-th; `dr <= N` the N best values; not `LIMIT N` |
| **Running total** | a total so far, by day | `sum(x) OVER (ORDER BY d)`: up to the current row and the rows tied with it |
| **rank (pandas)** | the same ranking on a DataFrame | `groupby("k")["x"].rank(ascending=False, method="first")`, `"min"`, `"dense"`; the default `"average"`; `transform("max")`; `cumsum()` |

## Key points

- A window function cannot go in `WHERE`: for the top N of each group, number each partition's rows into a table first, then keep those numbered N or less; `LIMIT N` cuts the whole result, not each group.
- `row_number()` numbers rows 1, 2, 3; `rank()` gives tied rows the same number and skips (1, 2, 2, 4); `dense_rank()` skips none (1, 2, 2, 3); an aggregate with `ORDER BY` in its window is a running total, and tied rows share its value.
- A window function runs after `WHERE`: a rank is a place among the rows `WHERE` kept, so to keep each row's place in the whole, rank first, into a table, and filter after.
- Choose the function by what a tie must do: `row_number()` with a tiebreaker for at most N rows, `rank()` for everyone tied with the N-th, `dense_rank()` for the N best values; and say what the answer does with ties.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Every window function:** DuckDB 1.3's Window Functions, with `row_number`, `rank`, `dense_rank` and the aggregates over a window.
- **Filtering in one statement:** DuckDB 1.3's QUALIFY Clause, the first of the Four more things above.
- **A tutorial:** PostgreSQL 16's Window Functions, `OVER`, `PARTITION BY`, `ORDER BY` and `rank()`, step by step.
- **The pandas side:** pandas 2.2's DataFrameGroupBy.rank, its `method` and `ascending`.

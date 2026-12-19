---
title: "Lab: Window Functions and Rankings: Every Row Kept"
unit: "II"
lesson: 13
type: lab
tags: [window functions, OVER, PARTITION BY, row_number, rank, dense_rank, top N, running total, "NULL", pandas, SQL, earthquakes, duckdb]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Window Functions and Rankings: Every Row Kept

**Goal:** on the earthquake catalog, put a month's or a year's value beside each row, number the strongest earthquakes
three ways, find the three strongest of each month, keep a running total, rank the same rows in pandas, and choose a
ranking for two readers and for the most felt earthquake of each day. This lab goes with the concept page
[Window Functions and Rankings: Every Row Kept](l13_concept_window_functions.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 puts a value beside each row, Step 2 numbers the strongest earthquakes three ways, Step 3 finds the three strongest of each month, Step 4 keeps a running total, Step 5 ranks the same rows in pandas, and the two exercises of *Your Turn* choose a ranking for a news page and a seismologist, and for the most felt earthquake of each day. In class: the Setup and Steps 1 and 2; afterwards: Steps 3, 4 and 5 and the two exercises of *Your Turn*. Each Step runs a given cell; then you predict, in a text cell, what your own query will print, and run it. A cell that creates a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u02_analytical/l13_lab_window_functions.ipynb)

## Setup

As in Lessons 9 to 12, SQL runs from Python: `con.sql("...")` returns a result the program keeps using. The data is
Lesson 1's saved copy of the USGS earthquake catalog, built as in Lessons 9 and 10: each `time` on Puerto Rico's clock,
with its `day` and its `month`. This time it goes into a DuckDB table in memory, read from the DataFrame `frame` by its
name, as in Lesson 10. There is nothing to install: Colab has DuckDB and pandas.

```python
import json
from pathlib import Path

import duckdb
import pandas as pd
import requests

COPY = Path("../u01_relational/data/quakes_2020.geojson")
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/quakes_2020.geojson"
if COPY.exists():                                   # in the course's folder
    saved = json.loads(COPY.read_text(encoding="utf-8"))
else:                                               # on Colab: from the course's site
    reply = requests.get(URL, timeout=60)
    reply.raise_for_status()
    saved = reply.json()

rows = []
for event in saved["features"]:
    p = event["properties"]
    rows.append({"id": event["id"], "time": p["time"],
                 "mag": p["mag"], "felt": p["felt"]})
frame = pd.DataFrame(rows)
frame["time"] = (pd.to_datetime(frame["time"], unit="ms").dt.floor("s")
                 - pd.Timedelta(hours=4))           # Puerto Rico's clock
frame["day"] = frame["time"].dt.date                # Puerto Rico's day
frame["month"] = frame["time"].dt.strftime("%Y-%m")

con = duckdb.connect()                              # a database in memory
con.sql("""
    CREATE TABLE quakes AS
    SELECT id, time, day, month, mag, CAST(felt AS INTEGER) AS felt
    FROM frame""")
n, first, last = con.sql("""
    SELECT count(*), min(day), max(day)
    FROM quakes""").fetchone()
print(f"{n:,} earthquakes, {first} to {last}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
7,088 earthquakes, 2019-12-28 to 2020-12-31
~~~
</details>

The table is `quakes(id, time, day, month, mag, felt)`, with no key declared. Its columns and DuckDB's types:

| column | type |
|---|---|
| `id` | `VARCHAR` |
| `time` | `TIMESTAMP_NS` |
| `day` | `DATE` |
| `month` | `VARCHAR` |
| `mag` | `DOUBLE` |
| `felt` | `INTEGER` |

`felt` is the number of people who reported feeling the earthquake.
<!-- #endregion -->

Before ranking anything, Lesson 12's SQL says what the columns hold: how many rows, how many different values of `id`
and of `time`, how many rows have a `mag` and a `felt`, and how many months and days there are. Then the table's first
two rows, as stored.

```python
counts = con.sql("""
    SELECT count(*), count(DISTINCT id), count(DISTINCT time),
           count(mag), count(felt), count(DISTINCT month),
           count(DISTINCT day)
    FROM quakes""").fetchone()
print(counts)
newest = con.sql("""
    SELECT time
    FROM quakes
    LIMIT 2""").fetchall()
for row in newest:
    print(row[0])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
(7088, 7088, 7086, 7088, 1643, 13, 370)
2020-12-31 21:15:42
2020-12-31 20:14:07
~~~
</details>

In order: 7,088 rows, 7,088 different ids, 7,086 different times, 7,088 rows with a `mag`, 1,643 with a `felt`, 13
months and 370 days. So `id` identifies an earthquake and `time` does not: two pairs of earthquakes share a second
(Step 2 finds them). `felt` is `NULL` in most rows, since only 1,643 of the 7,088 have a report; Python prints a `NULL`
as `None`. `mag` has no `NULL`. The last two lines show that the table keeps the file's order, newest first. A
magnitude has one or two decimals (`4.63`), as the catalog stores it.
<!-- #endregion -->

## Step 1: A value beside each row

The cell below makes two summaries with `GROUP BY`, as in Lesson 12: `months`, one row for each month, and `days`, one
row for each day, each with its number of earthquakes, `events`. Then it puts each month beside the catalog's total.
`sum(events) OVER ()` is a window function: it is computed for each row from the rows of its window, and `OVER ()`
makes that window every row the query kept, here the whole table. Every row is kept, so each month gets the total beside it, and its percent of it.

```python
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

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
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
~~~
</details>

Thirteen months, thirteen rows, and the same 7,088 on each: the total of the whole table, set beside every row.
With the total beside each month, a share is one division: January 2020 holds 31.3% of the catalog's earthquakes, the
largest share of the 13 months.
<!-- #endregion -->

### Your part: each earthquake beside its month

**(a)** Each earthquake beside its month's largest magnitude, as `month_max`, and its month's number of earthquakes,
as `month_events`: each row's window is the rows of its own month (`PARTITION BY`,
[section 1 of the concept page](l13_concept_window_functions.qmd#c1-partition)). In a text cell, before you run it: how many rows
will the query return, and how many would `GROUP BY month` give?

```python
# n = len(con.sql("""
#     SELECT id, month, mag,
#            max(mag) OVER (____) AS month_max,
#            count(*) OVER (____) AS month_events
#     FROM quakes""").fetchall())
# print(f"with the windows: {n:,} rows")
# n = len(con.sql("""
#     SELECT month, max(mag) AS month_max, count(*) AS month_events
#     FROM quakes
#     GROUP BY ____""").fetchall())
# print(f"with GROUP BY month: {n} rows")
```

**(b)** From `days`, each day's `events`, its month's events, as `month_events`, and the day's percent of them, with
one decimal, as `pct`, the three largest `pct` first. Which month are those days in, and why that month?

```python
# for day, events, month_events, pct in con.sql("""
#     SELECT day, events,
#            sum(events) OVER (____) AS month_events,
#            round(100 * events / sum(events) OVER (____), 1) AS pct
#     FROM days
#     ORDER BY pct DESC, day
#     LIMIT 3""").fetchall():
#     print(f"{day} {events:3} {month_events:5,} {pct:5.1f}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
n = len(con.sql("""
    SELECT id, month, mag,
           max(mag) OVER (PARTITION BY month) AS month_max,
           count(*) OVER (PARTITION BY month) AS month_events
    FROM quakes""").fetchall())
print(f"with the windows: {n:,} rows")
n = len(con.sql("""
    SELECT month, max(mag) AS month_max, count(*) AS month_events
    FROM quakes
    GROUP BY month""").fetchall())
print(f"with GROUP BY month: {n} rows")
~~~

~~~text
with the windows: 7,088 rows
with GROUP BY month: 13 rows
~~~

The window functions keep every row: 7,088, each earthquake with its month's largest magnitude and count beside it.
`GROUP BY month` keeps one row for each month, 13, and the earthquakes themselves are gone.

~~~python
for day, events, month_events, pct in con.sql("""
    SELECT day, events,
           sum(events) OVER (PARTITION BY month) AS month_events,
           round(100 * events / sum(events) OVER (PARTITION BY month), 1) AS pct
    FROM days
    ORDER BY pct DESC, day
    LIMIT 3""").fetchall():
    print(f"{day} {events:3} {month_events:5,} {pct:5.1f}")
~~~

~~~text
2019-12-31  36   115  31.3
2019-12-28  35   115  30.4
2019-12-29  33   115  28.7
~~~

All three are in December 2019. The file's December has only 4 days, from 2019-12-28 on, so its 115 earthquakes are
shared by few days, and each day's share is large. The first `pct`, 31.3, is also January 2020's in the cell above:
two different shares, a day's of its month and a month's of the catalog, equal by chance.
</details>
<!-- #endregion -->

## Step 2: Three ways to number

The year's strongest earthquakes, numbered three ways. `ORDER BY` inside `OVER` orders the rows for the function.
`row_number()` gives 1, 2, 3, ... with no repeat; tied rows would get their numbers in an order the query does not say,
so its `ORDER BY` adds a tiebreaker, `time, id`. `rank()` gives tied rows the same rank and skips the places they take;
`dense_rank()` gives them the same number and skips none. The `ORDER BY rn` at the end orders the printed rows.

```python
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

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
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
~~~
</details>

The two 5.6 earthquakes tie. `row_number()` numbers them 4 and 5, the earlier first, by its tiebreaker. `rank()` gives
both 4, and the next magnitude, 5.4, rank 6: five rows come before it. `dense_rank()` gives both 4 and the 5.4 a 5: four
different magnitudes come before it. The three 5.2 rows show the same thing again: 8, 9 and 10 by `rn`, 8 by `rk`, 7 by
`dr`.
<!-- #endregion -->

### Your part: further down, days, and the tiebreaker

**(a)** The eleventh row has magnitude 5.0. In a text cell, before you run anything: what are its `rk` and `dr`? Then
run the same query with `LIMIT 16`: how many rows share that magnitude, and what are the sixteenth row's `rk` and `dr`?

```python
# for time, mag, rn, rk, dr in con.sql("""
#     SELECT time, mag,
#            row_number() OVER (ORDER BY mag DESC, time, id) AS rn,
#            rank() OVER (ORDER BY mag DESC) AS rk,
#            dense_rank() OVER (ORDER BY mag DESC) AS dr
#     FROM quakes
#     ORDER BY rn
#     LIMIT ____""").fetchall():
#     print(f"{time}  {mag:.1f} {rn:3} {rk:3} {dr:3}")
```

**(b)** Rank `days` by `events`, most first, with `rank()`. Which is the first day outside January 2020, at which rank,
and tied with which day?

```python
# for day, events, rk in con.sql("""
#     SELECT day, events, rank() OVER (ORDER BY ____) AS rk
#     FROM days
#     ORDER BY rk, day
#     LIMIT 19""").fetchall():
#     print(f"{day} {events:4} {rk:3}")
```

**(c)** The same rows, stored in another order: `by_time` holds `quakes` sorted by `time`. Number the rows of both
tables with `row_number()`, as `rn`, by magnitude alone, strongest first: no tiebreaker. Which `id` gets 4 in each?

```python
# con.sql("""
#     CREATE TABLE by_time AS
#     SELECT * FROM quakes
#     ORDER BY time""")
# for table in ["quakes", "by_time"]:
#     for quake_id, time, mag, rn in con.sql(f"""
#         SELECT id, time, mag,
#                row_number() OVER (ORDER BY ____) AS rn
#         FROM {table}
#         ORDER BY rn
#         LIMIT 5""").fetchall():
#         print(f"{table:8} {quake_id:13} {time} {mag:.1f} {rn}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for time, mag, rn, rk, dr in con.sql("""
    SELECT time, mag,
           row_number() OVER (ORDER BY mag DESC, time, id) AS rn,
           rank() OVER (ORDER BY mag DESC) AS rk,
           dense_rank() OVER (ORDER BY mag DESC) AS dr
    FROM quakes
    ORDER BY rn
    LIMIT 16""").fetchall():
    print(f"{time}  {mag:.1f} {rn:3} {rk:3} {dr:3}")
~~~

~~~text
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
2019-12-28 21:06:00  5.0  11  11   8
2020-01-07 04:29:49  5.0  12  11   8
2020-01-07 04:50:45  5.0  13  11   8
2020-01-25 16:20:38  5.0  14  11   8
2020-02-04 10:45:55  5.0  15  11   8
2020-01-06 10:51:17  4.9  16  16   9
~~~

The eleventh row has `rk` 11, since ten rows come before it, and `dr` 8, since seven different magnitudes do. Five
rows share 5.0, all with `rk` 11 and `dr` 8. The sixteenth, 4.9, has `rk` 16 and `dr` 9: `rank()` skipped the four
places after the tie, `dense_rank()` skipped none.

~~~python
for day, events, rk in con.sql("""
    SELECT day, events, rank() OVER (ORDER BY events DESC) AS rk
    FROM days
    ORDER BY rk, day
    LIMIT 19""").fetchall():
    print(f"{day} {events:4} {rk:3}")
~~~

~~~text
2020-01-07  207   1
2020-01-11  170   2
2020-01-06  134   3
2020-01-12  113   4
2020-01-08  112   5
2020-01-13   96   6
2020-01-14   95   7
2020-01-16   91   8
2020-01-10   83   9
2020-01-15   81  10
2020-01-09   79  11
2020-01-17   75  12
2020-01-01   73  13
2020-01-02   69  14
2020-01-18   66  15
2020-01-20   65  16
2020-01-19   62  17
2020-06-28   62  17
2020-02-01   59  19
~~~

The first day outside January 2020 is 2020-06-28, with 62 earthquakes, at rank 17, tied with 2020-01-19. The next day
gets rank 19: the tie takes places 17 and 18.

~~~python
con.sql("""
    CREATE TABLE by_time AS
    SELECT * FROM quakes
    ORDER BY time""")
for table in ["quakes", "by_time"]:
    for quake_id, time, mag, rn in con.sql(f"""
        SELECT id, time, mag,
               row_number() OVER (ORDER BY mag DESC) AS rn
        FROM {table}
        ORDER BY rn
        LIMIT 5""").fetchall():
        print(f"{table:8} {quake_id:13} {time} {mag:.1f} {rn}")
~~~

~~~text
quakes   pr2020007007  2020-01-07 04:24:27 6.4 1
quakes   pr2020011010  2020-01-11 08:54:45 5.9 2
quakes   pr2020006006  2020-01-06 06:32:18 5.8 3
quakes   pr2020007010  2020-01-07 07:18:43 5.6 4
quakes   us70006vm9    2020-01-07 04:34:01 5.6 5
by_time  pr2020007007  2020-01-07 04:24:27 6.4 1
by_time  pr2020011010  2020-01-11 08:54:45 5.9 2
by_time  pr2020006006  2020-01-06 06:32:18 5.8 3
by_time  us70006vm9    2020-01-07 04:34:01 5.6 4
by_time  pr2020007010  2020-01-07 07:18:43 5.6 5
~~~

With DuckDB 1.3.2, 4 went to pr2020007010 on `quakes` and to us70006vm9 on `by_time`. They are the two tied at 5.6:
us70006vm9 at 2020-01-07 04:34:01 and pr2020007010 at 2020-01-07 07:18:43. The same rows, stored in another order,
gave another answer, and both answers follow the query: it does not say which of two tied rows comes first. With the tiebreaker `time, id`, as in the
cell above, there is one answer.
</details>
<!-- #endregion -->

Why `time, id` and not `time` alone? Because two earthquakes can share a second. The query below finds the times with
more than one earthquake: the time, how many, the two ids, and the smallest and the largest magnitude.

```python
same_second = con.sql("""
    SELECT time, count(*) AS events, min(id), max(id), min(mag), max(mag)
    FROM quakes
    GROUP BY time
    HAVING count(*) > 1
    ORDER BY time""").fetchall()
for time, events, low_id, high_id, low, high in same_second:
    print(f"{time} {events} {low_id} {high_id} {low} {high}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
2020-01-07 09:00:22 2 pr2020007462 us70006vq3 2.91 4.4
2020-02-09 17:39:14 2 pr2020040043 pr2020040258 3.33 3.33
~~~
</details>

Two seconds, two earthquakes each. In the first pair the magnitudes differ, so `mag DESC` already orders them; the
second pair ties in `mag` too, at 3.33, and in `time`, so only `id` ends that tie.
<!-- #endregion -->

## Step 3: The top three of each month

"The three strongest earthquakes of each month": `GROUP BY month` gives one row for each month, with its largest
magnitude and no earthquake attached; `ORDER BY mag DESC LIMIT 3` gives three rows for the whole catalog. The question
needs every row kept, each with its place within its month. The cell below makes `ranked` first, as a table: every
earthquake with its three numbers within its month, `PARTITION BY month` before the `ORDER BY`. Then it counts the rows
that each number keeps with `<= 3`.

```python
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

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
rn <= 3: 39 rows
rk <= 3: 40 rows
dr <= 3: 41 rows
~~~
</details>

Three queries, no error, three answers. `rn <= 3` keeps three rows in each of the 13 months, 39. `rank()` and
`dense_rank()` keep more where earthquakes of one month tie: 40 and 41. Which rows did the question ask for? It does not
say what to do with a tie.
<!-- #endregion -->

### Your part: the filter, the ties, and a colleague's query

**(a)** Write the filter in the ranking query itself, `WHERE rank() OVER (PARTITION BY month ORDER BY mag DESC) <= 3`,
with no table made first. In a text cell: what does DuckDB answer, and why? (The cell is left commented: a refused
query would stop the notebook.)

```python
# con.sql("""
#     SELECT month, time, mag
#     FROM quakes
#     WHERE ____ <= 3""")
```

**(b)** Which months have more than three rows with `rk <= 3`, and which with `dr <= 3`? Then print June 2020's rows
with `rk <= 3`.

```python
# for column in ["rk", "dr"]:
#     for month, events in con.sql(f"""
#         SELECT month, count(*) AS events
#         FROM ranked
#         WHERE {column} <= 3
#         GROUP BY month
#         HAVING ____
#         ORDER BY month""").fetchall():
#         print(f"{column} <= 3: {month}, {events} rows")
# for time, mag, rn, rk, dr in con.sql("""
#     SELECT time, mag, rn, rk, dr
#     FROM ranked
#     WHERE ____
#     ORDER BY rn""").fetchall():
#     print(f"{time} {mag:5} {rn:3} {rk:3} {dr:3}")
```

**(c)** A colleague answers the question with `SELECT month, time, mag FROM quakes ORDER BY mag DESC LIMIT 3`. Which
months does it show?

```python
# for month, time, mag in con.sql("""
#     SELECT month, time, mag
#     FROM quakes
#     ORDER BY mag DESC
#     LIMIT 3""").fetchall():
#     print(month, time, mag)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
con.sql("""
    SELECT month, time, mag
    FROM quakes
    WHERE rank() OVER (PARTITION BY month ORDER BY mag DESC) <= 3""")
~~~

~~~text
Binder Error: WHERE clause cannot contain window functions!
~~~

`WHERE` runs before the window functions: it chooses the rows that a window function then ranks, so it cannot read a
rank that does not exist yet. That is why `ranked` is made first, as a table, and the filter reads it.

~~~python
for column in ["rk", "dr"]:
    for month, events in con.sql(f"""
        SELECT month, count(*) AS events
        FROM ranked
        WHERE {column} <= 3
        GROUP BY month
        HAVING count(*) > 3
        ORDER BY month""").fetchall():
        print(f"{column} <= 3: {month}, {events} rows")
for time, mag, rn, rk, dr in con.sql("""
    SELECT time, mag, rn, rk, dr
    FROM ranked
    WHERE month = '2020-06' AND rk <= 3
    ORDER BY rn""").fetchall():
    print(f"{time} {mag:5} {rn:3} {rk:3} {dr:3}")
~~~

~~~text
rk <= 3: 2020-06, 4 rows
dr <= 3: 2019-12, 4 rows
dr <= 3: 2020-06, 4 rows
2020-06-28 02:42:42   4.8   1   1   1
2020-06-23 16:34:02  4.63   2   2   2
2020-06-13 01:52:34   4.5   3   3   3
2020-06-28 18:48:49   4.5   4   3   3
~~~

With `rk <= 3`, only June 2020 has more than three rows; with `dr <= 3`, December 2019 and June 2020. In June, two
earthquakes of 4.5 tie at the third place: `rn` numbers them 3 and 4, `rank()` and `dense_rank()` give both 3.

~~~python
for month, time, mag in con.sql("""
    SELECT month, time, mag
    FROM quakes
    ORDER BY mag DESC
    LIMIT 3""").fetchall():
    print(month, time, mag)
~~~

~~~text
2020-01 2020-01-07 04:24:27 6.4
2020-01 2020-01-11 08:54:45 5.9
2020-01 2020-01-06 06:32:18 5.8
~~~

Only 2020-01: `LIMIT 3` keeps the three strongest of the whole catalog, which are all in January 2020, not three of
each month.
</details>
<!-- #endregion -->

## Step 4: A running total

An aggregate with `ORDER BY` in its window runs, on each row, over the rows of the window up to that row in that order,
the rows tied with it included: a running total. The cell below makes `running`, each day with its earthquakes and the
earthquakes so far, then finds the first day by which half of the catalog's earthquakes had happened.

```python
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

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
2019-12-28   35     35
2019-12-29   33     68
2019-12-30   11     79
2019-12-31   36    115
half of the 7,088 by 2020-03-21: 3,558
~~~
</details>

Each day's `so_far` is its own `events` plus the day before's `so_far`: 35, then 35 + 33 = 68, and so on. December 2019
ends at 115, the month's count in Step 1. Half of the catalog's 7,088 earthquakes, 3,544, had happened by 2020-03-21,
less than three months into 2020: January alone has 2,215 of them, the most of any month (Step 1).
<!-- #endregion -->

### Your part: tied days, and the strong earthquakes

**(a)** On `quakes`, a running count two ways: in the order of `day`, as `so_far`, and one earthquake at a time, in
the order of `time`, then `id`, as `one_by_one`; the earliest earthquake first. In a text cell, before you run it:
what are the earliest earthquake's two values, and why do they differ?

```python
# for time, day, so_far, one_by_one in con.sql("""
#     SELECT time, day,
#            count(*) OVER (ORDER BY ____) AS so_far,
#            count(*) OVER (ORDER BY ____) AS one_by_one
#     FROM quakes
#     ORDER BY time, id
#     LIMIT 3""").fetchall():
#     print(f"{time} {day} {so_far:3} {one_by_one:3}")
```

**(b)** The earthquakes of magnitude 4 or more, each with the running count of their day:
`CREATE TABLE strong AS SELECT day, count(*) OVER (ORDER BY day) AS so_far FROM quakes WHERE mag >= 4`. How many are
they, and by which day had half of them happened?

```python
# con.sql("""
#     CREATE TABLE strong AS
#     SELECT day, count(*) OVER (ORDER BY day) AS so_far
#     FROM quakes
#     WHERE ____""")
# n = con.sql("SELECT count(*) FROM strong").fetchone()[0]
# day, so_far = con.sql(f"""
#     SELECT day, so_far
#     FROM strong
#     WHERE so_far >= ____
#     ORDER BY day
#     LIMIT 1""").fetchone()
# print(f"{n} strong earthquakes; half of them by {day}: {so_far}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for time, day, so_far, one_by_one in con.sql("""
    SELECT time, day,
           count(*) OVER (ORDER BY day) AS so_far,
           count(*) OVER (ORDER BY time, id) AS one_by_one
    FROM quakes
    ORDER BY time, id
    LIMIT 3""").fetchall():
    print(f"{time} {day} {so_far:3} {one_by_one:3}")
~~~

~~~text
2019-12-28 00:35:39 2019-12-28  35   1
2019-12-28 03:06:22 2019-12-28  35   2
2019-12-28 05:09:50 2019-12-28  35   3
~~~

The earliest earthquake has `so_far` 35 and `one_by_one` 1. Ordered by `day`, the first day's earthquakes are tied
rows, so each of them counts the whole day, 35. Ordered by `time, id`, no two rows tie, and the count goes up one row
at a time.

~~~python
con.sql("""
    CREATE TABLE strong AS
    SELECT day, count(*) OVER (ORDER BY day) AS so_far
    FROM quakes
    WHERE mag >= 4""")
n = con.sql("SELECT count(*) FROM strong").fetchone()[0]
day, so_far = con.sql(f"""
    SELECT day, so_far
    FROM strong
    WHERE so_far >= {n} / 2
    ORDER BY day
    LIMIT 1""").fetchone()
print(f"{n} strong earthquakes; half of them by {day}: {so_far}")
~~~

~~~text
140 strong earthquakes; half of them by 2020-01-13: 72
~~~

There are 140 earthquakes of magnitude 4 or more, and half of them had happened by 2020-01-13, when the count reached 72:
the strong ones came early, in the first weeks of January 2020. `WHERE` chose the rows before the count ran, so
`so_far` counts only the strong earthquakes.
</details>
<!-- #endregion -->

## Step 5: The same ranking in pandas

As in Lesson 10, `.df()` turns a result into a pandas DataFrame. pandas ranks a column within groups with
`groupby(...)[...].rank(method=...)`. The query orders the rows by `time, id`, the order of `rn`'s tiebreaker: with
`method="first"`, pandas numbers tied rows in the DataFrame's order. `mag` has no missing value (Setup's counts: 7,088 rows
with a `mag`), and the methods are compared with SQL's three functions on such a column only. `method="min"` gives
tied rows the smallest of their places, as `rank()` does; the count of rows with a rank of 3 or less is Step 3's for
`rk`.

```python
top = con.sql("""
    SELECT month, time, mag
    FROM quakes
    ORDER BY time, id""").df()
ranks = top.groupby("month")["mag"].rank(method="min", ascending=False)
print(f"min: {(ranks <= 3).sum()} rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
min: 40 rows
~~~
</details>

40 rows, Step 3's count for `rk <= 3`. `(ranks <= 3)` is a column of `True` and `False`, and `.sum()` counts the
`True`s.
<!-- #endregion -->

### Your part: the other methods, and pandas' default

**(a)** The same count with `method="first"` and with `method="dense"`. Which of Step 3's counts is each?

```python
# for method in ["first", "dense"]:
#     ranks = top.groupby("month")["mag"].rank(method=____, ascending=False)
#     print(f"{method}: {(ranks <= 3).sum()} rows")
```

**(b)** With no `method`: the count, and June 2020's four smallest ranks, those of the rows that `rank()` kept in Step 3.
The cell puts the ranks in a column of `top`, `average`, and DuckDB reads the DataFrame by its name. Why fewer rows
than any of SQL's three functions gave?

```python
# ranks = top.groupby("month")["mag"].rank(ascending=False)
# print(f"default: {(ranks <= 3).sum()} rows")
# top["average"] = ranks
# for time, mag, average in con.sql("""
#     SELECT time, mag, average
#     FROM top
#     WHERE month = ____
#     ORDER BY average, time
#     LIMIT 4""").fetchall():
#     print(f"{time} {mag:5} {average}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for method in ["first", "dense"]:
    ranks = top.groupby("month")["mag"].rank(method=method, ascending=False)
    print(f"{method}: {(ranks <= 3).sum()} rows")
~~~

~~~text
first: 39 rows
dense: 41 rows
~~~

`method="first"` is `row_number()` with the tiebreaker `time, id`, 39; `method="dense"` is `dense_rank()`, 41.

~~~python
ranks = top.groupby("month")["mag"].rank(ascending=False)
print(f"default: {(ranks <= 3).sum()} rows")
top["average"] = ranks
for time, mag, average in con.sql("""
    SELECT time, mag, average
    FROM top
    WHERE month = '2020-06'
    ORDER BY average, time
    LIMIT 4""").fetchall():
    print(f"{time} {mag:5} {average}")
~~~

~~~text
default: 38 rows
2020-06-28 02:42:42   4.8 1.0
2020-06-23 16:34:02  4.63 2.0
2020-06-13 01:52:34   4.5 3.5
2020-06-28 18:48:49   4.5 3.5
~~~

38 rows, fewer than the 39, 40 and 41 of SQL's functions. June 2020's ranks are 1.0, 2.0, 3.5, 3.5. pandas' default,
`method="average"`, gives tied rows the average of their places: June 2020's two 4.5 earthquakes take the third and
fourth places, so each gets 3.5, which is above 3, and both go. pandas' default `rank` is not `rank()`.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: Three a month, for two readers

A news page prints, for its year in review, the three strongest earthquakes of each month, three lines for each month.
A seismologist asks for every earthquake at least as strong as its month's third. Use the table `ranked` of Step 3.

**(a)** For each reader: the ranking function, its `ORDER BY`, and which of Step 3's counts is its list's.

**(b)** In June 2020, which earthquake does the news page leave out, and what must the page say about it?

**(c)** An editor wants, for December 2019, "its three largest magnitudes, and every earthquake that reached them".
Which function, and which rows?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** The news page wants three lines, no more: `row_number()`, ordered by `mag DESC, time, id`, and `rn <= 3`, the
smallest count, 39. The seismologist wants every earthquake tied with the third: `rank()`, ordered by `mag DESC`, and
`rk <= 3`, the middle count, 40.

~~~python
for time, mag, rn in con.sql("""
    SELECT time, mag, rn
    FROM ranked
    WHERE month = '2020-06' AND rk = 3
    ORDER BY rn""").fetchall():
    print(f"{time} {mag:5} {rn:3}")
for time, mag, dr in con.sql("""
    SELECT time, mag, dr
    FROM ranked
    WHERE month = '2019-12' AND dr <= 3
    ORDER BY rn""").fetchall():
    print(f"{time} {mag:5} {dr:3}")
~~~

~~~text
2020-06-13 01:52:34   4.5   3
2020-06-28 18:48:49   4.5   4
2019-12-28 21:06:00   5.0   1
2019-12-28 18:35:37   4.7   2
2019-12-28 21:21:14   4.7   2
2019-12-28 03:06:22   4.4   3
~~~

**(b)** The first two lines: in June 2020 two earthquakes of 4.5 tie at the third place, and `rn` gives 4 to the later
one, at 2020-06-28 18:48:49. The news page leaves it out, so it must say that of tied earthquakes it lists the earlier.

**(c)** `dense_rank()` and `dr <= 3`: the three largest magnitudes, 5.0, 4.7 and 4.4, and every earthquake with one of
them, four rows, since two earthquakes of 4.7 tie.
</details>
<!-- #endregion -->

### Exercise 2: The most felt earthquake of each day

A colleague wants the most felt earthquake of each day, and writes

~~~sql
CREATE TABLE felt_rank AS
SELECT day, time, mag, felt,
       row_number() OVER (PARTITION BY day ORDER BY felt DESC) AS rn
FROM quakes
~~~

then keeps the rows with `rn = 1`.

**(a)** How many rows does that give, and in how many of them is `felt` `NULL`? Which days are those, and why is a
`NULL` first there?

**(b)** Rank only the earthquakes with a report, into a table `felt_reported`, with `rn` and `rk`, both partitioned by
`day` and ordered by `felt DESC`. How many days does `rn = 1` list?

**(c)** With `rk = 1`: how many rows, and on how many days do rows tie at the top? Which function should the list use,
and what does it say of those days?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
con.sql("""
    CREATE TABLE felt_rank AS
    SELECT day, time, mag, felt,
           row_number() OVER (PARTITION BY day ORDER BY felt DESC) AS rn
    FROM quakes""")
n, missing = con.sql("""
    SELECT count(*), count(*) - count(felt)
    FROM felt_rank
    WHERE rn = 1""").fetchone()
print(f"rn = 1: {n} rows, {missing} with felt NULL")
silent = con.sql("""
    SELECT day
    FROM quakes
    GROUP BY day
    HAVING count(felt) = 0""").fetchall()
print(f"days with no report: {len(silent)}")
felt, rk = con.sql("""
    SELECT felt, rank() OVER (ORDER BY felt DESC) AS rk
    FROM quakes
    ORDER BY rk DESC
    LIMIT 1""").fetchone()
print(f"last: felt {felt}, rk {rk:,}")
~~~

~~~text
rn = 1: 370 rows, 66 with felt NULL
days with no report: 66
last: felt None, rk 1,644
~~~

**(a)** 370 rows, one for each day, and in 66 of them `felt` is `NULL`. Those are the 66 days with no report at all.
DuckDB ranks a `NULL` last, not out (see
[Four more things, on the concept page](l13_concept_window_functions.qmd#to-read-later)): over the whole catalog, the 5,445 `NULL`s
(7,088 rows less Setup's 1,643 with a `felt`) all get one rank, 1,644, which is 1 plus the 1,643 rows with a `felt`.
On a day where every `felt` is `NULL`, nothing comes before them, so one of them is first.

~~~python
con.sql("""
    CREATE TABLE felt_reported AS
    SELECT day, time, mag, felt,
           row_number() OVER (PARTITION BY day ORDER BY felt DESC) AS rn,
           rank() OVER (PARTITION BY day ORDER BY felt DESC) AS rk
    FROM quakes
    WHERE felt IS NOT NULL""")
n = con.sql("""
    SELECT count(*)
    FROM felt_reported
    WHERE rn = 1""").fetchone()[0]
print(f"rn = 1: {n} days")
n = con.sql("""
    SELECT count(*)
    FROM felt_reported
    WHERE rk = 1""").fetchone()[0]
tied = con.sql("""
    SELECT day
    FROM felt_reported
    WHERE rk = 1
    GROUP BY day
    HAVING count(*) > 1""").fetchall()
print(f"rk = 1: {n} rows, {len(tied)} days with a tie")
~~~

~~~text
rn = 1: 304 days
rk = 1: 354 rows, 35 days with a tie
~~~

**(b)** `rn = 1` lists 304 days, one row each: the days with at least one report.

**(c)** `rk = 1` gives 354 rows: on 35 days, two or more earthquakes tie for the most reports. The list should use
`rank()`, which lists every tied earthquake, or `row_number()` with a tiebreaker that the list states. On those 35 days
"the" most felt earthquake is not one earthquake.
</details>
<!-- #endregion -->

## Summary

- A window function computes a value for each row from the rows of its window, and keeps every row. `OVER ()` makes the
  window every row the query kept, here the whole table: each month beside the catalog's 7,088. `PARTITION BY month` makes it the row's own month:
  7,088 rows with their month's largest and count, where `GROUP BY month` gives 13.
- `row_number()` numbers rows with no repeat, `rank()` gives tied rows one rank and skips the places they take,
  `dense_rank()` skips none. The two 5.6 earthquakes got 4 and 5, 4 and 4, 4 and 4, and the next magnitude 6, 6 and 5.
- With no tiebreaker, `row_number()` over tied rows is not one answer: on `quakes` and on `by_time` the same query
  numbered different earthquakes 4. `time, id` decides it, since two pairs of earthquakes share a second.
- A window function runs after `WHERE`, so `WHERE` refuses it and chooses the rows it ranks. The top three of each
  month comes from `ranked`, made first as a table: 39, 40 and 41 rows by `rn`, `rk` and `dr`; `LIMIT 3` gave three
  rows of January 2020 only.
- An aggregate with `ORDER BY` in its window is a running total, and tied rows share it: 35 for every earthquake of the
  first day. Half of the 7,088 earthquakes had happened by 2020-03-21, half of the 140 strong ones by 2020-01-13.
- pandas' `rank` with `method="first"`, `"min"` and `"dense"` gave Step 3's 39, 40 and 41; its default, the average,
  gave 38. Choose the function by what a tie must do: at most N rows, every tied row, or the N best values; and say
  what the answer does with ties. Lesson 14 goes on with window functions, to a moving average.

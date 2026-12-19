---
title: "Lab: CTEs, lag and lead: Growth and Moving Averages"
unit: "II"
lesson: 14
type: lab
tags: [CTE, WITH, lag, lead, window functions, growth, moving average, frame, calendar, "NULL", pandas, SQL, earthquakes, duckdb]
difficulty: intermediate
duration: "80 mins"
---

# Lab: CTEs, lag and lead: Growth and Moving Averages

**Goal:** on the earthquake catalog, write a query of several steps as one statement, put the previous earthquake's time
beside each earthquake, average each day with the six days before it, compare each month with the month before, do the
same in pandas, and judge two figures a colleague would publish: a growth and a weekly average. This lab goes with the
concept page [CTEs, lag and lead: Growth and Moving Averages](l14_concept_cte_lag_lead.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 writes two steps as one statement, Step 2 takes the time since the previous earthquake, Step 3 averages each day with the days before it, Step 4 compares each month with the month before, Step 5 does the same week in pandas, and the two exercises of *Your Turn* judge a growth and a weekly average. In class: the Setup and Steps 1 and 2; afterwards: Steps 3, 4 and 5 and the two exercises of *Your Turn*. Each Step runs a given cell; then you predict, in a text cell, what your own query will print, and run it. A cell that creates a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u02_analytical/l14_lab_cte_lag_lead.ipynb)

## Setup

As in Lessons 9 to 13, the SQL runs from Python: `con.sql(...)` sends a query to DuckDB, and the program keeps using its
result. The cell below is Lesson 13's Setup, unchanged. It reads Lesson 1's saved copy of the USGS catalog, puts each
time on Puerto Rico's clock, adds its `day` and its `month`, and loads it into a DuckDB table in memory. Nothing to
install: Colab has DuckDB, pandas and requests.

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

The table is `quakes(id, time, day, month, mag, felt)`, one row for each of the catalog's 7,088 earthquakes. `id`
identifies an earthquake and `time` does not: two pairs of earthquakes share a second (Lesson 13). So every Step that
orders earthquakes orders them by `time, id`, and the key `id` decides between two earthquakes of the same second.
<!-- #endregion -->

## Step 1: One statement, two steps

In Lesson 13 the strongest earthquake of each month took two statements: one made the table `ranked`, the next read it,
since a `WHERE` cannot read a window function's value. Here `ranked` is a CTE: `WITH ranked AS (...)` names the
ranking for one statement, and the query after it reads `ranked` as a table, with the filter `rn = 1` in its `WHERE`.
`row_number()` with the tiebreaker `time, id` numbers each month's earthquakes with no repeat, so `rn = 1` keeps one
earthquake a month, its strongest.

```python
strongest = con.sql("""
    WITH ranked AS (
        SELECT month, time, mag,
               row_number() OVER (PARTITION BY month
                                  ORDER BY mag DESC, time, id) AS rn
        FROM quakes
    )
    SELECT month, time, mag
    FROM ranked
    WHERE rn = 1
    ORDER BY month""").fetchall()
for month, time, mag in strongest:
    print(f"{month}  {time}  {mag}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
2019-12  2019-12-28 21:06:00  5.0
2020-01  2020-01-07 04:24:27  6.4
2020-02  2020-02-04 10:45:55  5.0
2020-03  2020-03-06 08:40:43  4.8
2020-04  2020-04-26 22:44:49  4.1
2020-05  2020-05-02 07:13:18  5.4
2020-06  2020-06-28 02:42:42  4.8
2020-07  2020-07-03 16:49:45  5.3
2020-08  2020-08-06 23:27:00  4.8
2020-09  2020-09-27 00:28:08  4.1
2020-10  2020-10-06 19:03:02  4.05
2020-11  2020-11-26 03:07:45  4.71
2020-12  2020-12-24 12:56:39  4.8
~~~
</details>

Thirteen rows, one for each month of the catalog, from one statement and no table left behind. Had two earthquakes of a
month shared its largest magnitude, `rn = 1` would have kept the earlier one. The next cell, with `rank()`, counts the
earthquakes tied at the top of their month.
<!-- #endregion -->

```python
tied = con.sql("""
    WITH ranked AS (
        SELECT month,
               rank() OVER (PARTITION BY month
                            ORDER BY mag DESC) AS rk
        FROM quakes
    )
    SELECT count(*)
    FROM ranked
    WHERE rk = 1""").fetchone()[0]
print(f"{tied} rows with rk = 1")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
13 rows with rk = 1
~~~
</details>

13 rows with `rk = 1` in 13 months: each month has exactly one earthquake at its largest magnitude, so here `rn = 1` and
`rk = 1` keep the same earthquakes.
<!-- #endregion -->

### Your part: the top three, a CTE after its statement, and two CTEs

**(a)** How many earthquakes are tied with their month's third strongest or above, that is, have `rk <= 3`? Write it as
one statement, with a CTE and `rank()` (Lesson 13 made a table first). Predict first: can the answer be more than 39,
three for each of the 13 months?

```python
# tied = con.sql("""
#     WITH ranked AS (
#         SELECT month,
#                rank() OVER (PARTITION BY month
#                             ORDER BY mag DESC) AS rk
#         FROM quakes
#     )
#     SELECT count(*)
#     FROM ranked
#     WHERE ____""").fetchone()[0]
# print(f"{tied} rows with rk <= 3")
```

**(b)** In the next cell, `SELECT count(*) FROM ranked`, after the statement above has run. In a text cell: what does
DuckDB answer, and why? (The cell is left commented: a refused query would stop the notebook.)

```python
# con.sql("""
#     SELECT count(*)
#     FROM ranked""").fetchone()
```

**(c)** Two CTEs in one statement: `days`, each day's `events` with its `month`, then `ranked_days`, which reads `days`
and ranks each day within its month, most events first. Print the busiest day of each month.

```python
# for month, day, events in con.sql("""
#     WITH days AS (
#         SELECT day, month, count(*) AS events
#         FROM quakes
#         GROUP BY day, month
#     ),
#     ranked_days AS (
#         SELECT day, month, events,
#                rank() OVER (PARTITION BY month
#                             ORDER BY ____) AS rk
#         FROM ____
#     )
#     SELECT month, day, events
#     FROM ranked_days
#     WHERE rk = 1
#     ORDER BY month""").fetchall():
#     print(f"{month}  {day}  {events:3}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
tied = con.sql("""
    WITH ranked AS (
        SELECT month,
               rank() OVER (PARTITION BY month
                            ORDER BY mag DESC) AS rk
        FROM quakes
    )
    SELECT count(*)
    FROM ranked
    WHERE rk <= 3""").fetchone()[0]
print(f"{tied} rows with rk <= 3")
~~~

~~~text
40 rows with rk <= 3
~~~

40, one more than 39: `rank()` gives tied earthquakes one rank, so a tie at the third place keeps both. Lesson 13 found
it in June 2020, the only month with four rows at `rk <= 3`. The filter `rk <= 3` reads the CTE, so the whole question is
one statement.

~~~python
con.sql("""
    SELECT count(*)
    FROM ranked""").fetchone()
~~~

~~~text
Catalog Error: Table with name ranked does not exist!
Did you mean "quakes"?
~~~

The CTE ended with its statement: `ranked` was a name inside the query above, not a table in the database. A table made
with `CREATE TABLE ... AS`, as in Lesson 13, stays until it is dropped; a CTE has to be written again in each statement
that reads it.

~~~python
for month, day, events in con.sql("""
    WITH days AS (
        SELECT day, month, count(*) AS events
        FROM quakes
        GROUP BY day, month
    ),
    ranked_days AS (
        SELECT day, month, events,
               rank() OVER (PARTITION BY month
                            ORDER BY events DESC) AS rk
        FROM days
    )
    SELECT month, day, events
    FROM ranked_days
    WHERE rk = 1
    ORDER BY month""").fetchall():
    print(f"{month}  {day}  {events:3}")
~~~

~~~text
2019-12  2019-12-31   36
2020-01  2020-01-07  207
2020-02  2020-02-01   59
2020-03  2020-03-20   32
2020-04  2020-04-05   33
2020-05  2020-05-02   54
2020-06  2020-06-28   62
2020-07  2020-07-03   50
2020-08  2020-08-07   20
2020-09  2020-09-07   18
2020-10  2020-10-06   17
2020-11  2020-11-18   20
2020-12  2020-12-24   44
~~~

Thirteen rows, one a month: with `rank()`, two days tied at the top of a month would both have been kept, and no month
has such a tie. `ranked_days` reads `days`, the CTE before it, and the outer query reads `ranked_days`: three steps, one
statement. The busiest day of the catalog is 2020-01-07, with 207 earthquakes.
</details>
<!-- #endregion -->

## Step 2: The time since the previous earthquake

`lag(time) OVER (ORDER BY time, id)` gives, on each row, the time of the earthquake before it in the window's order; the
tiebreaker `id` decides which of two earthquakes of the same second comes first. A timestamp minus a timestamp is an
interval, so `since` is the time since the previous earthquake. `gaps` is made as a table, not a CTE, since the parts
below read it several times.

```python
con.sql("""
    CREATE TABLE gaps AS
    SELECT id, time, mag,
           time - lag(time) OVER (ORDER BY time, id) AS since
    FROM quakes""")
first_rows = con.sql("""
    SELECT time, mag, since
    FROM gaps
    ORDER BY time, id
    LIMIT 3""").fetchall()
longest = con.sql("""
    SELECT time, mag, since
    FROM gaps
    ORDER BY since DESC
    LIMIT 3""").fetchall()
for time, mag, since in first_rows + longest:
    print(f"{time}  {mag:4}  {since}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
2019-12-28 00:35:39  3.16  None
2019-12-28 03:06:22   4.4  2:30:43
2019-12-28 05:09:50  2.94  2:03:28
2020-11-11 05:15:16  2.83  1 day, 3:45:14
2020-11-29 01:44:11  3.42  1 day, 0:54:34
2020-12-28 18:14:35  3.46  23:15:13
~~~
</details>

The first three rows of the catalog, then the three longest waits. Python prints an interval as a `timedelta`: `2:30:43`
is two hours, 30 minutes and 43 seconds, and `1 day, 3:45:14` a day and almost four hours. The catalog's first
earthquake has `since` `None`, Python's `NULL`: it has no row before it. The longest wait of the catalog ended on
2020-11-11, after more than a day with no earthquake.
<!-- #endregion -->

### Your part: NULLs, zeros, the next earthquake, and where the WHERE goes

**(a)** Before running: how many rows of `gaps` have `since` `NULL`, and how many `0:00:00`? Why? Then count them.
(A zero interval is written `INTERVAL 0 SECOND`.)

```python
# for since, events in con.sql("""
#     SELECT since, count(*) AS events
#     FROM gaps
#     WHERE ____
#     GROUP BY since
#     ORDER BY since""").fetchall():
#     print(f"{str(since):>7}  {events}")
```

**(b)** Put `PARTITION BY month` in the window, in a CTE `prev`, and count the rows whose `since` is `NULL`. Predict
first.

```python
# print(con.sql("""
#     WITH prev AS (
#         SELECT time - lag(time) OVER (____
#                                       ORDER BY time, id) AS since
#         FROM quakes
#     )
#     SELECT count(*)
#     FROM prev
#     WHERE since IS NULL""").fetchone()[0], "rows with since NULL")
```

**(c)** In a CTE `nexts`, with `lead`: for the year's strongest earthquake, the time until the next earthquake,
`until_next`, and the next one's magnitude, `after`.

```python
# for time, until_next, after in con.sql("""
#     WITH nexts AS (
#         SELECT time, mag, id,
#                ____ AS until_next,
#                lead(mag) OVER (ORDER BY time, id) AS after
#         FROM quakes
#     )
#     SELECT time, until_next, after
#     FROM nexts
#     ORDER BY mag DESC, time, id
#     LIMIT 1""").fetchall():
#     print(f"{time}  {until_next}  {after}")
```

**(d)** The same earthquake's `since` twice: from a query that takes `lag` with `WHERE mag >= 5`, and from `gaps`
with the same `WHERE`. Predict first: the same interval? In a text cell, say what each one answers.

```python
# for time, mag, since in con.sql("""
#     SELECT time, mag,
#            time - lag(time) OVER (ORDER BY time, id) AS since
#     FROM quakes
#     WHERE ____
#     ORDER BY mag DESC, time, id
#     LIMIT 1""").fetchall():
#     print(f"WHERE first: {time}  {mag}  {since}")
# for time, mag, since in con.sql("""
#     SELECT time, mag, since
#     FROM gaps
#     WHERE ____
#     ORDER BY mag DESC, time, id
#     LIMIT 1""").fetchall():
#     print(f"from gaps:   {time}  {mag}  {since}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for since, events in con.sql("""
    SELECT since, count(*) AS events
    FROM gaps
    WHERE since IS NULL OR since = INTERVAL 0 SECOND
    GROUP BY since
    ORDER BY since""").fetchall():
    print(f"{str(since):>7}  {events}")
~~~

~~~text
0:00:00  2
   None  1
~~~

One `NULL`: the catalog's first earthquake has no row before it. Two zeros: two pairs of earthquakes share a second
(Lesson 13), and in each pair the second one's row before is the first one, at the same second.

~~~python
print(con.sql("""
    WITH prev AS (
        SELECT time - lag(time) OVER (PARTITION BY month
                                      ORDER BY time, id) AS since
        FROM quakes
    )
    SELECT count(*)
    FROM prev
    WHERE since IS NULL""").fetchone()[0], "rows with since NULL")
~~~

~~~text
13 rows with since NULL
~~~

13, one for each month: with `PARTITION BY month`, `lag` stops at the month's edge, so each month's first earthquake
has no row before it. The time since the previous earthquake, which happened in the month before, is lost; the question
"how long since the previous earthquake" wants the window with no partition.

~~~python
for time, until_next, after in con.sql("""
    WITH nexts AS (
        SELECT time, mag, id,
               lead(time) OVER (ORDER BY time, id) - time AS until_next,
               lead(mag) OVER (ORDER BY time, id) AS after
        FROM quakes
    )
    SELECT time, until_next, after
    FROM nexts
    ORDER BY mag DESC, time, id
    LIMIT 1""").fetchall():
    print(f"{time}  {until_next}  {after}")
~~~

~~~text
2020-01-07 04:24:27  0:05:22  5.0
~~~

The year's strongest earthquake, the 6.4 of 2020-01-07, was followed 5 minutes and 22 seconds later by one of magnitude
5.0. `lead` looks at the row after, where `lag` looks at the row before.

~~~python
for time, mag, since in con.sql("""
    SELECT time, mag,
           time - lag(time) OVER (ORDER BY time, id) AS since
    FROM quakes
    WHERE mag >= 5
    ORDER BY mag DESC, time, id
    LIMIT 1""").fetchall():
    print(f"WHERE first: {time}  {mag}  {since}")
for time, mag, since in con.sql("""
    SELECT time, mag, since
    FROM gaps
    WHERE mag >= 5
    ORDER BY mag DESC, time, id
    LIMIT 1""").fetchall():
    print(f"from gaps:   {time}  {mag}  {since}")
~~~

~~~text
WHERE first: 2020-01-07 04:24:27  6.4  21:52:09
from gaps:   2020-01-07 04:24:27  6.4  0:03:27
~~~

Two answers, to two questions. A window function runs after `WHERE`: in the first query the `WHERE` kept only the
earthquakes of 5 or more, so `lag` chose the row before among them, and 21:52:09 is the time since the previous
earthquake of 5 or more. In `gaps`, `lag` ran over every earthquake and the `WHERE` came after, so 0:03:27 is the time
since the previous earthquake of any size. The question decides which query is right.
</details>
<!-- #endregion -->

## Step 3: Day by day, and a week's average

Two CTEs: `days` counts each day's earthquakes, and `smoothed` reads it. `change` is the day's events minus the day
before's, and `week_avg` averages the frame `ROWS BETWEEN 6 PRECEDING AND CURRENT ROW`: the day's row and the six rows
before it, in the order of `day`. The window functions run in `smoothed`, over every day; only then the outer `WHERE`
chooses the nine days to print, so the first day printed still has its six days before.

```python
week = con.sql("""
    WITH days AS (
        SELECT day, count(*) AS events
        FROM quakes
        GROUP BY day
    ),
    smoothed AS (
        SELECT day, events,
               events - lag(events) OVER (ORDER BY day) AS change,
               avg(events) OVER (ORDER BY day
                   ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS week_avg
        FROM days
    )
    SELECT day, events, change, week_avg
    FROM smoothed
    WHERE day >= '2020-01-04' AND day <= '2020-01-12'
    ORDER BY day""").fetchall()
print("day         events  change  week_avg")
for day, events, change, week_avg in week:
    print(f"{day}  {events:6}  {change:6}  {week_avg:8.1f}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
day         events  change  week_avg
2020-01-04      17     -27      40.4
2020-01-05      20       3      38.6
2020-01-06     134     114      56.1
2020-01-07     207      73      80.6
2020-01-08     112     -95      86.1
2020-01-09      79     -33      87.6
2020-01-10      83       4      93.1
2020-01-11     170      87     115.0
2020-01-12     113     -57     128.3
~~~
</details>

`change` jumps up and down from one day to the next: +114, then -95 two days later. `week_avg` moves more slowly, since
each day is a seventh of its frame: from 2020-01-06 on it rises on every day printed, from 56.1 to 128.3, while the busy
days stay in the frame.
<!-- #endregion -->

### Your part: the first frame, the busiest week, and rows or days

**(a)** Before running: on the catalog's first day, 2019-12-28, what is `week_avg`, and how many days does its frame
average? Write your prediction, then run the given cell below, which prints that day.

```python
print("day         events  change  week_avg")
for day, events, change, week_avg in con.sql("""
    WITH days AS (
        SELECT day, count(*) AS events
        FROM quakes
        GROUP BY day
    ),
    smoothed AS (
        SELECT day, events,
               events - lag(events) OVER (ORDER BY day) AS change,
               avg(events) OVER (ORDER BY day
                   ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS week_avg
        FROM days
    )
    SELECT day, events, change, week_avg
    FROM smoothed
    ORDER BY day
    LIMIT 1""").fetchall():
    print(f"{day}  {events:6}  {str(change):>6}  {week_avg:8.1f}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
day         events  change  week_avg
2019-12-28      35    None      35.0
~~~
</details>

The first day has 35 earthquakes and no row before it: its frame holds one row, itself, and `week_avg` is 35.0. The
frame's first six rows are shorter than seven, and their averages are over the rows there are. `change` is `None`, the
`NULL` of a first row: there is no day before to subtract, which is not a change of 0.
<!-- #endregion -->

**(b)** Which day has the highest `week_avg`? Change only the outer query's `ORDER BY`.

```python
# print("day         events  change  week_avg")
# for day, events, change, week_avg in con.sql("""
#     WITH days AS (
#         SELECT day, count(*) AS events
#         FROM quakes
#         GROUP BY day
#     ),
#     smoothed AS (
#         SELECT day, events,
#                events - lag(events) OVER (ORDER BY day) AS change,
#                avg(events) OVER (ORDER BY day
#                    ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS week_avg
#         FROM days
#     )
#     SELECT day, events, change, week_avg
#     FROM smoothed
#     ORDER BY ____
#     LIMIT 1""").fetchall():
#     print(f"{day}  {events:6}  {str(change):>6}  {week_avg:8.1f}")
```

**(c)** Is a frame of seven rows a week here? Count the rows of `days`, and the days from the first to the last, both
included (a date minus a date is a whole number of days).

```python
# print("rows, days:", con.sql("""
#     WITH days AS (
#         SELECT day, count(*) AS events
#         FROM quakes
#         GROUP BY day
#     )
#     SELECT count(*), ____
#     FROM days""").fetchone())
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
print("day         events  change  week_avg")
for day, events, change, week_avg in con.sql("""
    WITH days AS (
        SELECT day, count(*) AS events
        FROM quakes
        GROUP BY day
    ),
    smoothed AS (
        SELECT day, events,
               events - lag(events) OVER (ORDER BY day) AS change,
               avg(events) OVER (ORDER BY day
                   ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS week_avg
        FROM days
    )
    SELECT day, events, change, week_avg
    FROM smoothed
    ORDER BY week_avg DESC
    LIMIT 1""").fetchall():
    print(f"{day}  {events:6}  {str(change):>6}  {week_avg:8.1f}")
~~~

~~~text
day         events  change  week_avg
2020-01-12     113     -57     128.3
~~~

The busiest week of the catalog ends on 2020-01-12, the last day the cell above printed: the seven days from 2020-01-06
to 2020-01-12 average 128.3 earthquakes a day, though that day itself had 57 fewer than the day before. With no `WHERE`
in the outer query, the `ORDER BY` ranks every day.

~~~python
print("rows, days:", con.sql("""
    WITH days AS (
        SELECT day, count(*) AS events
        FROM quakes
        GROUP BY day
    )
    SELECT count(*), max(day) - min(day) + 1
    FROM days""").fetchone())
~~~

~~~text
rows, days: (370, 370)
~~~

370 rows for the 370 days from 2019-12-28 to 2020-12-31: every day of the catalog has an earthquake, so here seven rows
are seven days. Exercise 2 takes a table where they are not.
</details>
<!-- #endregion -->

## Step 4: Month over month

`months` counts each month's earthquakes. The query puts beside each month the month before's events, `before`, and
the percent growth, `100 * (events - before) / before`, rounded to one decimal. The first month has no row before it, so
its `before` and `pct` are `NULL`. `str()` prints them `None`; a width such as `{before:7}` would refuse a `None`.

```python
growth = con.sql("""
    WITH months AS (
        SELECT month, count(*) AS events
        FROM quakes
        GROUP BY month
    )
    SELECT month, events,
           lag(events) OVER (ORDER BY month) AS before,
           round(100 * (events - lag(events) OVER (ORDER BY month))
                 / lag(events) OVER (ORDER BY month), 1) AS pct
    FROM months
    ORDER BY month""").fetchall()
print("month    events  before     pct")
for month, events, before, pct in growth:
    print(f"{month} {events:7} {str(before):>7} {str(pct):>7}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
month    events  before     pct
2019-12     115    None    None
2020-01    2215     115  1826.1
2020-02     810    2215   -63.4
2020-03     622     810   -23.2
2020-04     533     622   -14.3
2020-05     541     533     1.5
2020-06     461     541   -14.8
2020-07     521     461    13.0
2020-08     292     521   -44.0
2020-09     272     292    -6.8
2020-10     243     272   -10.7
2020-11     188     243   -22.6
2020-12     275     188    46.3
~~~
</details>

January 2020 is up 1826.1 percent on December 2019. That December row is the catalog's, which starts on 2019-12-28:
Exercise 1 asks what the figure compares. December 2019's growth is `None`: there is no month before to grow from.
<!-- #endregion -->

### Your part: reading the growth, and a WHERE before lag

**(a)** From the table above, in a text cell: the largest fall in percent, and its month; the months that grew.

**(b)** A colleague wants only the months from June 2020 on, and adds `WHERE month >= '2020-06'` to the query that
takes `lag` (the CTE kept). Predict June's `before`, then uncomment and run the colleague's cell. Then fix it, so that June
compares with May: keep the window in a second CTE, `prev`, and filter in the outer query.

```python
# for month, events, before in con.sql("""
#     WITH months AS (
#         SELECT month, count(*) AS events
#         FROM quakes
#         GROUP BY month
#     )
#     SELECT month, events,
#            lag(events) OVER (ORDER BY month) AS before
#     FROM months
#     WHERE month >= '2020-06'
#     ORDER BY month
#     LIMIT 2""").fetchall():
#     print(f"{month} {events:7} {str(before):>7}")
```

```python
# for month, events, before in con.sql("""
#     WITH months AS (
#         SELECT month, count(*) AS events
#         FROM quakes
#         GROUP BY month
#     ),
#     prev AS (
#         SELECT month, events,
#                lag(events) OVER (ORDER BY month) AS before
#         FROM ____
#     )
#     SELECT month, events, before
#     FROM prev
#     WHERE ____
#     ORDER BY month
#     LIMIT 2""").fetchall():
#     print(f"{month} {events:7} {str(before):>7}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** The largest fall is February 2020's, -63.4 percent, from 2,215 earthquakes to 810. The months that grew, with a
positive `pct`: 2020-01, 2020-05, 2020-07 and 2020-12.

**(b)**

~~~text
2020-06     461    None
2020-07     521     461
~~~

~~~python
for month, events, before in con.sql("""
    WITH months AS (
        SELECT month, count(*) AS events
        FROM quakes
        GROUP BY month
    ),
    prev AS (
        SELECT month, events,
               lag(events) OVER (ORDER BY month) AS before
        FROM months
    )
    SELECT month, events, before
    FROM prev
    WHERE month >= '2020-06'
    ORDER BY month
    LIMIT 2""").fetchall():
    print(f"{month} {events:7} {str(before):>7}")
~~~

~~~text
2020-06     461     541
2020-07     521     461
~~~

In the colleague's query the `WHERE` ran before `lag`: May was gone, June was the window's first row, and its `before`
is `NULL`, though May had 541 earthquakes. In `prev`, `lag` runs over every month; the outer `WHERE` then keeps June on,
and June's `before` is May's 541.
</details>
<!-- #endregion -->

## Step 5: The same week in pandas

`.df()` (Lesson 10) turns a result into a pandas DataFrame. `daily` holds each day's events, in the order of `day`, and
`rolled = daily["events"].rolling(7).mean()` averages each row with the six rows before it, in the DataFrame's order.
The cell puts `rolled` beside the events and prints the first eight days.

```python
daily = con.sql("""
    SELECT day, count(*) AS events
    FROM quakes
    GROUP BY day
    ORDER BY day""").df()
rolled = daily["events"].rolling(7).mean()
daily["rolled"] = rolled
print(daily.head(8).round(1))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
         day  events  rolled
0 2019-12-28      35     NaN
1 2019-12-29      33     NaN
2 2019-12-30      11     NaN
3 2019-12-31      36     NaN
4 2020-01-01      73     NaN
5 2020-01-02      69     NaN
6 2020-01-03      44    43.0
7 2020-01-04      17    40.4
~~~
</details>

pandas prints a missing value `NaN`. `rolled` is `NaN` on the first six days and starts on the seventh, 2020-01-03.
On 2020-01-04 it is 40.4, Step 3's `week_avg` for that day.
<!-- #endregion -->

### Your part: the NaNs, and pandas with the rows there are

**(a)** Before running: how many `NaN` are there in `rolled`, and in `daily["events"].shift()`, pandas' `lag`? Why?

```python
# print("rolling(7):", rolled.isna().sum(), "NaN")
# print("shift():", ____.isna().sum(), "NaN")
```

**(b)** With `rolling(7, min_periods=1)`, compare pandas' average with Step 3's `week_avg`, on every day: put SQL's
`week_avg` in `daily`, and count the days where the two agree to 6 decimals.

```python
# daily["week_avg"] = con.sql("""
#     WITH days AS (
#         SELECT day, count(*) AS events
#         FROM quakes
#         GROUP BY day
#     ),
#     smoothed AS (
#         SELECT day,
#                avg(events) OVER (ORDER BY day
#                    ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS week_avg
#         FROM days
#     )
#     SELECT week_avg
#     FROM smoothed
#     ORDER BY day""").df()["week_avg"]
# print("same to 6 decimals:",
#       (daily["events"].rolling(____).mean().round(6)
#        == daily["week_avg"].round(6)).sum(), "of", len(daily), "days")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
print("rolling(7):", rolled.isna().sum(), "NaN")
print("shift():", daily["events"].shift().isna().sum(), "NaN")
~~~

~~~text
rolling(7): 6 NaN
shift(): 1 NaN
~~~

`rolling(7)` waits for seven rows, so the first six days have no average; `shift()` has no row before the first day,
as `lag` gives `NULL` there.

~~~python
daily["week_avg"] = con.sql("""
    WITH days AS (
        SELECT day, count(*) AS events
        FROM quakes
        GROUP BY day
    ),
    smoothed AS (
        SELECT day,
               avg(events) OVER (ORDER BY day
                   ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS week_avg
        FROM days
    )
    SELECT week_avg
    FROM smoothed
    ORDER BY day""").df()["week_avg"]
print("same to 6 decimals:",
      (daily["events"].rolling(7, min_periods=1).mean().round(6)
       == daily["week_avg"].round(6)).sum(), "of", len(daily), "days")
~~~

~~~text
same to 6 decimals: 370 of 370 days
~~~

The same average on all 370 days: with `min_periods=1`, pandas averages the rows there are, as SQL's frame does on its
first six rows. pandas works in the DataFrame's order, so `daily` had to be ordered by `day`, as the SQL window is.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: What the January figure compares

A report prints Step 4's growths: January 2020, up 1826.1 percent on the month before, and December 2020, up 46.3
percent.

**(a)** For December 2019, January 2020, November 2020 and December 2020: each month's events, the days the catalog
covers in it, and the events per day, in a CTE `rates`. Every day of the catalog has an earthquake (Step 3), so the days
covered are `count(DISTINCT day)`.

**(b)** The growth of the events per day for January 2020 and for December 2020, from the rates as computed: round only
when printing.

**(c)** In a text cell: which figure should the report print for each month, and what for December 2019?

**Hint:** `count(*) / count(DISTINCT day)` is a rate per day. A second CTE, `prev`, can put `lag` beside each row of
`rates`; check which month is the row before each one.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
print("month    events  days  per_day")
for month, events, days, per_day in con.sql("""
    WITH rates AS (
        SELECT month, count(*) AS events,
               count(DISTINCT day) AS days,
               count(*) / count(DISTINCT day) AS per_day
        FROM quakes
        WHERE month IN ('2019-12', '2020-01', '2020-11', '2020-12')
        GROUP BY month
    )
    SELECT month, events, days, per_day
    FROM rates
    ORDER BY month""").fetchall():
    print(f"{month} {events:7} {days:5} {per_day:8.1f}")
~~~

~~~text
month    events  days  per_day
2019-12     115     4     28.8
2020-01    2215    31     71.5
2020-11     188    30      6.3
2020-12     275    31      8.9
~~~

~~~python
for month, pct in con.sql("""
    WITH rates AS (
        SELECT month, count(*) / count(DISTINCT day) AS per_day
        FROM quakes
        WHERE month IN ('2019-12', '2020-01', '2020-11', '2020-12')
        GROUP BY month
    ),
    prev AS (
        SELECT month, per_day,
               lag(per_day) OVER (ORDER BY month) AS before
        FROM rates
    )
    SELECT month, 100 * (per_day - before) / before AS pct
    FROM prev
    WHERE month IN ('2020-01', '2020-12')
    ORDER BY month""").fetchall():
    print(f"{month}  growth per day {pct:6.1f}")
~~~

~~~text
2020-01  growth per day  148.5
2020-12  growth per day   41.6
~~~

**(c)** In `rates`, December 2019 is the row before January 2020 and November 2020 the row before December 2020, as
wanted; November's own row has January before it, which is why the outer `WHERE` keeps only the two months asked for.

- **January 2020:** the growth per day, 148.5 percent. The catalog's December 2019 holds four days, so the plain
  1826.1 percent compares 31 days with four. Per day, January was still a sharp rise: 71.5 earthquakes a day against
  28.8.
- **December 2020:** the growth per day too, 41.6 percent, so that both months are measured alike. Here the two
  months are whole and a day apart in length (31 days and 30), so the plain 46.3 percent is close: 4.7 points from the
  rate's figure, where January's two figures are 1677.6 points apart.
- **December 2019:** no growth, `NULL`: the catalog has no month before it. Never 0, which would say the month did not
  change.

</details>
<!-- #endregion -->

### Exercise 2: A week of strong earthquakes

A colleague charts the strong earthquakes' weekly average, magnitude 4 or more, with this query:

```python
# The colleague's query, to start from
# con.sql("""
#     WITH strong AS (
#         SELECT day, count(*) AS events
#         FROM quakes
#         WHERE mag >= 4
#         GROUP BY day
#     )
#     SELECT day, events,
#            round(avg(events) OVER (ORDER BY day
#                ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 1) AS week_avg
#     FROM strong
#     ORDER BY day""")
```

**(a)** Its `week_avg` on 2020-07-03, and the first day of that day's frame (`lag(day, 6)`).

**(b)** Over a calendar: a CTE `calendar`, one row for each day from 2019-12-28 to 2020-12-31, then `strong` from it
with `LEFT JOIN quakes AS q ON q.day = c.day AND q.mag >= 4`, counted with `count(q.id)`. The same day's `week_avg`.

**(c)** In each table, how many rows, and how many with `week_avg` 1 or more? In a text cell: why can the colleague's
`week_avg` never be below 1? Which table should the chart use?

**Hint:** `SELECT CAST(range AS DATE) AS day FROM range(DATE '2019-12-28', DATE '2021-01-01', INTERVAL 1 DAY)` makes
the calendar: `range` includes its start and stops before its stop. The condition `q.mag >= 4` goes in the `ON`, so that
a day with no strong earthquake keeps its row, with a count of 0 (Lesson 11).

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for day, events, week_avg, before in con.sql("""
    WITH strong AS (
        SELECT day, count(*) AS events
        FROM quakes
        WHERE mag >= 4
        GROUP BY day
    ),
    smoothed AS (
        SELECT day, events,
               round(avg(events) OVER (ORDER BY day
                   ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 1) AS week_avg,
               lag(day, 6) OVER (ORDER BY day) AS before
        FROM strong
    )
    SELECT day, events, week_avg, before
    FROM smoothed
    WHERE day = '2020-07-03'""").fetchall():
    print(f"colleague: {day}  {events}  {week_avg}  frame from {before}")
for day, events, week_avg in con.sql("""
    WITH calendar AS (
        SELECT CAST(range AS DATE) AS day
        FROM range(DATE '2019-12-28', DATE '2021-01-01', INTERVAL 1 DAY)
    ),
    strong AS (
        SELECT c.day, count(q.id) AS events
        FROM calendar AS c
        LEFT JOIN quakes AS q ON q.day = c.day AND q.mag >= 4
        GROUP BY c.day
    ),
    smoothed AS (
        SELECT day, events,
               round(avg(events) OVER (ORDER BY day
                   ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 1) AS week_avg
        FROM strong
    )
    SELECT day, events, week_avg
    FROM smoothed
    WHERE day = '2020-07-03'""").fetchall():
    print(f"calendar:  {day}  {events}  {week_avg}")
~~~

~~~text
colleague: 2020-07-03  3  1.7  frame from 2020-06-01
calendar:  2020-07-03  3  1.0
~~~

~~~python
days = con.sql("""
    WITH strong AS (
        SELECT day, count(*) AS events
        FROM quakes
        WHERE mag >= 4
        GROUP BY day
    )
    SELECT count(*)
    FROM strong""").fetchone()[0]
one_or_more = con.sql("""
    WITH strong AS (
        SELECT day, count(*) AS events
        FROM quakes
        WHERE mag >= 4
        GROUP BY day
    ),
    smoothed AS (
        SELECT day,
               round(avg(events) OVER (ORDER BY day
                   ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 1) AS week_avg
        FROM strong
    )
    SELECT count(*)
    FROM smoothed
    WHERE week_avg >= 1""").fetchone()[0]
print(f"colleague: {days} rows, {one_or_more} with week_avg >= 1")
days = con.sql("""
    WITH calendar AS (
        SELECT CAST(range AS DATE) AS day
        FROM range(DATE '2019-12-28', DATE '2021-01-01', INTERVAL 1 DAY)
    )
    SELECT count(*)
    FROM calendar""").fetchone()[0]
one_or_more = con.sql("""
    WITH calendar AS (
        SELECT CAST(range AS DATE) AS day
        FROM range(DATE '2019-12-28', DATE '2021-01-01', INTERVAL 1 DAY)
    ),
    strong AS (
        SELECT c.day, count(q.id) AS events
        FROM calendar AS c
        LEFT JOIN quakes AS q ON q.day = c.day AND q.mag >= 4
        GROUP BY c.day
    ),
    smoothed AS (
        SELECT day,
               round(avg(events) OVER (ORDER BY day
                   ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 1) AS week_avg
        FROM strong
    )
    SELECT count(*)
    FROM smoothed
    WHERE week_avg >= 1""").fetchone()[0]
print(f"calendar:  {days} rows, {one_or_more} with week_avg >= 1")
~~~

~~~text
colleague: 50 rows, 50 with week_avg >= 1
calendar:  370 rows, 42 with week_avg >= 1
~~~

Each table's rows are counted at their source: the colleague's table has one row for each row of `strong`, since a
window function keeps every row, and the calendar's one for each day of `calendar`, which the `LEFT JOIN` keeps. The
outer `WHERE` runs after the averages, as in Step 3.

The colleague's table has 50 rows, all 50 with `week_avg` 1 or more; the calendar has 370, one for each day, and 42 of
them reach 1. The colleague's table has a row only for a day with a strong earthquake: `strong` groups the rows the
`WHERE` kept, so every row has 1 or more events, and an average of such numbers is 1 or more. Its frame of seven rows on
2020-07-03 runs back to 2020-06-01: seven days with strong earthquakes, spread over more than a month, not a week. The
calendar gives a day with no strong earthquake its row, with 0, so its frame is seven days: on 2020-07-03, 1.0 a day.
The chart should use the calendar's average: the colleague's shows a weekly rate that is never below 1 and whose "week"
can be a month.
</details>
<!-- #endregion -->

## Summary

- A CTE, `WITH name AS (...)`, names a step for one statement: `ranked` and a filter on `rk` gave the top of each month,
  and 40 rows with `rk <= 3`, with no table made first. Several CTEs, separated by commas, each read those before them
  (`days`, then `ranked_days`). A CTE is gone when its statement ends: the next statement's `ranked` was refused.
- `lag(time) OVER (ORDER BY time, id)` gave the time since the previous earthquake, `NULL` for the first, and `lead` the
  time until the next one. With `PARTITION BY month`, 13 rows had no row before, one for each month.
- A window function runs after `WHERE`: with `WHERE mag >= 5` before `lag`, the 6.4 came 21:52:09 after the previous
  earthquake of 5 or more; filtered after `lag`, 0:03:27 after the previous of any size. The question decides.
- `avg(events) OVER (ORDER BY day ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)` is a moving average of seven rows; the first
  day's frame holds one row. Seven rows were seven days because all 370 days have an earthquake.
- `100 * (x - lag(x)) / lag(x)` is a percent growth on the row before, `NULL` on the first row. January 2020's 1826.1
  percent compared 31 days with four; per day it was 148.5 percent.
- pandas' `shift()` and `rolling(7).mean()` give `NaN` where SQL gives `NULL` or a shorter frame;
  `rolling(7, min_periods=1)` matched SQL's average on every day.
- Over the strong earthquakes, which miss most days, a frame of seven rows reached back to 2020-06-01; a calendar, joined
  with `LEFT JOIN`, gives each day its row, so the frame is a week. Lesson 15 takes these queries to data at scale.

The [exercise page](l14_exercises_cte_lag_lead.qmd) practises the same queries on a small shop, by hand and in boxes
that run SQL in the page.

# Lesson 14: CTEs, lag and lead: Growth and Moving Averages

## Learning objectives

By the end of this lesson you will be able to:

- **Write** queries that (a) name a step with a CTE, one or several, and filter on a window function's value in one statement; (b) take the value of the row before or the row after with `lag` or `lead`, ordered and partitioned, for the time between two events, a change or a percent growth, on the row before or on the same period a year before; (c) average over a moving frame, `ROWS BETWEEN k PRECEDING AND CURRENT ROW`. *(Apply)*
- **Work out** by hand, on a small table, `lag` and `lead` with the first and last rows, a change, a percent growth and a moving average with its short first frames. *(Apply)*
- **Diagnose** a query with `lag`, `lead` or a frame that is refused or wrong: a window function's value in the same query's `WHERE`; a CTE read by the next statement; `lag` with no `PARTITION BY`, crossing groups; a `WHERE` that changes which row is the row before; a missing period that makes the row before another period; a frame of rows taken for a span of days; pandas' `rolling` and its `NaN`. *(Analyze)*
- **Choose**, for a change over time, the comparison (the row before, the period before over a calendar, the same period a year before, a rate per day) and the frame, and judge a growth figure: a short first period, a season that repeats, a missing period. *(Evaluate)*

> **Where this sits:** the sixth lesson of Module 2. Lesson 13 ranked rows inside their groups, in two statements; this lesson names a step inside one statement, and puts each row beside the row before it. Lesson 15 turns to data at scale.

> **Practice:** Lab --- CTEs, lag and lead · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters and sections 1 to 5 (of section 3's bookshop, everything up to and including the same quarter a year before; of section 4's calendar part, its first table), with the lab's Setup and Steps 1 and 2. For afterwards: four rows back, `lag(units, 4)`, and the calendar's query; **Three more things**, the common errors and the frequent question; the lab's Steps 3, 4 and 5 and its two exercises; and the exercise page.

Lesson 13 kept the strongest earthquakes of each month by making the ranked rows a table and then filtering it, two statements; this lesson does it in one, and then compares each row with the row before it.

## Why this matters

**"January 2020: earthquakes up 1,826.1%."** Count the course's catalog by month and put each month beside the month before: Step 4 of the lab does it, and January 2020 comes out at 1826.1 percent more earthquakes than December 2019. `GROUP BY month` gives each month alone, and a rank compares a row with every row of its window; a change needs each row beside the row before it. That is `lag`, this lesson's function.

The number is computed right. But compared with what? The catalog starts on 2019-12-28, and Exercise 1 of the lab asks what that January figure compares. The same need comes with "how long between two earthquakes?": each earthquake beside the one before. Four questions for this lesson: how to name a step inside one statement, which row is the row before, what a growth compares, and what a moving average averages.

## 1. One statement, several steps

### WITH: a step named for one statement

To follow each query by hand, Lesson 13's toy catalog again: nine invented earthquakes in three months, `quakes(id, day, month, mag, felt)`. The `id` follows the order of time; `felt` is the number of reports from people who felt it, `NULL` when there is no report.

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

Earthquakes 2 and 3 share a day, and so do 6 and 7.

Lesson 13 kept the strongest of each month in two statements: `CREATE TABLE ranked AS ...` with a `rank()` column, then a `WHERE` on that column. A window function cannot go in its own query's `WHERE`, which runs before the window functions. A **common table expression**, a CTE, names a query's result for one statement: the statement reads the name as it reads a table. In the general form,

``` sql
WITH name AS (
    SELECT ...
)
SELECT ...
FROM name
```

the query in parentheses runs first, and its rows are `name` for the rest of the statement. A window function's value is a column of `name`, so a filter on it goes in the query that reads the CTE. The two strongest of each month:

``` sql
WITH ranked AS (
    SELECT month, id, mag,
           rank() OVER (PARTITION BY month ORDER BY mag DESC) AS rk
    FROM quakes
)
SELECT month, id, mag, rk
FROM ranked
WHERE rk <= 2
ORDER BY month, rk, id
```

| month   |  id | mag |  rk |
|---------|----:|----:|----:|
| 2020-01 |   2 | 6.4 |   1 |
| 2020-01 |   3 | 5.6 |   2 |
| 2020-01 |   4 | 5.6 |   2 |
| 2020-02 |   6 | 5.0 |   1 |
| 2020-02 |   8 | 5.0 |   1 |
| 2020-03 |   9 | 4.8 |   1 |

By hand: in January, earthquake 2 (6.4) ranks 1, earthquakes 3 and 4 tie at 5.6 and both rank 2, and earthquakes 1 and 5 rank 4 and 5 and are left out. In February, 6 and 8 tie at 5.0 and rank 1, and 7 ranks 3. March has one earthquake. These are the same rows as Lesson 13's table and filter, in one statement.

Step 1 of the lab asks the catalog for the strongest earthquake of each month, with `row_number()` and a tiebreaker:

``` python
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

``` text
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
```

One row for each of the 13 months. Did `rn = 1` leave out an earthquake tied with the strongest? The same CTE with `rank()` counts the rows ranked 1:

``` python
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

``` text
13 rows with rk = 1
```

Thirteen rows ranked 1 in 13 months: no month ties at its strongest, so `rn = 1` drops none.

### Several steps, one statement

One `WITH` can name several steps, separated by commas, and each can read those before it. The busiest days of the toy: count each day's earthquakes, rank the days, keep rank 1.

``` sql
WITH per_day AS (
    SELECT day, count(*) AS events
    FROM quakes
    GROUP BY day
),
ranked_days AS (
    SELECT day, events,
           rank() OVER (ORDER BY events DESC) AS rk
    FROM per_day
)
SELECT day, events
FROM ranked_days
WHERE rk = 1
ORDER BY day
```

| day        | events |
|------------|-------:|
| 2020-01-07 |      2 |
| 2020-02-04 |      2 |

`per_day` has seven rows, one for each day with an earthquake: 2 on 2020-01-07 and on 2020-02-04, 1 on each other day. `ranked_days` reads `per_day` and ranks those seven rows; the two days with 2 tie, both rank 1, and `rank()` keeps both.

A CTE is gone when its statement ends. Run `SELECT * FROM per_day` as the next statement, and DuckDB refuses it, since no table has that name: "Catalog Error: Table with name per_day does not exist!" A table made with `CREATE TABLE ... AS` stays until it is dropped. So: a step that one statement reads is a CTE; a result that several statements read is a table, as the `gaps` of Step 2 of the lab.

## 2. The row before and the row after

### lag and lead

Section 4 needs the toy's days as a table, so make it once:

``` sql
CREATE TABLE days AS
SELECT day, count(*) AS events
FROM quakes
GROUP BY day
```

`lag(x)`, a window function, gives on each row the value of `x` on the row before it in the window's order; `lead(x)` gives it on the row after. `lag(x, k)` goes `k` rows back. Where there is no such row (the first row for `lag`, the first `k` for `lag(x, k)`, the last for `lead`; with `PARTITION BY`, each partition's first or last), the value is `NULL`:

``` sql
lag(x)    OVER (PARTITION BY ... ORDER BY ...)
lead(x)   OVER (PARTITION BY ... ORDER BY ...)
lag(x, k) OVER (PARTITION BY ... ORDER BY ...)
```

On the toy, each earthquake's day beside the day of the earthquake before, the days since it, and the days until the next:

``` sql
SELECT id, day,
       lag(day) OVER (ORDER BY day, id) AS before,
       day - lag(day) OVER (ORDER BY day, id) AS gap,
       lead(day) OVER (ORDER BY day, id) - day AS until_next
FROM quakes
ORDER BY day, id
```

|  id | day        | before     |  gap | until_next |
|----:|------------|------------|-----:|-----------:|
|   1 | 2020-01-06 | NULL       | NULL |          1 |
|   2 | 2020-01-07 | 2020-01-06 |    1 |          0 |
|   3 | 2020-01-07 | 2020-01-07 |    0 |          4 |
|   4 | 2020-01-11 | 2020-01-07 |    4 |          9 |
|   5 | 2020-01-20 | 2020-01-11 |    9 |         15 |
|   6 | 2020-02-04 | 2020-01-20 |   15 |          0 |
|   7 | 2020-02-04 | 2020-02-04 |    0 |         21 |
|   8 | 2020-02-25 | 2020-02-04 |   21 |         14 |
|   9 | 2020-03-10 | 2020-02-25 |   14 |       NULL |

By hand: earthquake 1 has no row before, so `before` and `gap` are `NULL`. Earthquake 4's row before is earthquake 3, of 2020-01-07: a gap of 4 days. Earthquake 6's is earthquake 5, of 2020-01-20: 11 days to the end of January and 4 into February, 15. Earthquake 9's is earthquake 8: 2020 is a leap year, so 4 days to the end of February and 10 into March, 14. Earthquake 9 has no row after: `until_next` is `NULL`. A date minus a date is a whole number of days, and a row's `gap` is the `until_next` of the row before: the same two days, subtracted.

Earthquakes 2 and 3 share a day. With `ORDER BY day` alone they tie, and the query does not say which of them is the row before the other. The tiebreaker decides: with `ORDER BY day, id`, earthquake 2 comes first and its gap is 1; with `ORDER BY day, id DESC`, earthquake 3 comes first and earthquake 2's gap is 0. A tiebreaker ending in a key leaves no rows tied, as in Lesson 13. With no `ORDER BY` in the window at all, nothing says which row is before.

With `PARTITION BY month`, `day - lag(day) OVER (PARTITION BY month ORDER BY day, id) AS gap` starts again in each month:

|  id |  gap |
|----:|-----:|
|   1 | NULL |
|   2 |    1 |
|   3 |    0 |
|   4 |    4 |
|   5 |    9 |
|   6 | NULL |
|   7 |    0 |
|   8 |   21 |
|   9 | NULL |

Each month's first earthquake (1, 6 and 9) has no row before in its month: `NULL`. `lag(x, k)` comes back in section 3.

Step 2 of the lab does it on the catalog, whose `time` is a timestamp:

``` python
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

``` text
2019-12-28 00:35:39  3.16  None
2019-12-28 03:06:22   4.4  2:30:43
2019-12-28 05:09:50  2.94  2:03:28
2020-11-11 05:15:16  2.83  1 day, 3:45:14
2020-11-29 01:44:11  3.42  1 day, 0:54:34
2020-12-28 18:14:35  3.46  23:15:13
```

A timestamp minus a timestamp is an interval, which Python prints as hours, minutes and seconds: `2:30:43` is 2 hours, 30 minutes and 43 seconds, and `1 day, 3:45:14` is a day and almost 4 hours. The first row's `since` is `NULL`, printed by Python as `None`. The last three lines are the longest quiets of the year: the longest ended at 2020-11-11 05:15:16, after `1 day, 3:45:14` with no earthquake.

### Before or after the WHERE

A window function runs after `WHERE` (Lesson 13). So a `WHERE` in the query that takes `lag` chooses which rows can be the row before, while the same condition in a query that reads a CTE comes after `lag`, and keeps rows whose row before was any row. Two questions on the toy show the difference. "Days since the previous earthquake of magnitude 5 or more":

``` sql
SELECT id, mag,
       day - lag(day) OVER (ORDER BY day, id) AS gap
FROM quakes
WHERE mag >= 5
ORDER BY id
```

|  id | mag |  gap |
|----:|----:|-----:|
|   1 | 5.2 | NULL |
|   2 | 6.4 |    1 |
|   3 | 5.6 |    0 |
|   4 | 5.6 |    4 |
|   6 | 5.0 |   24 |
|   8 | 5.0 |   21 |

"For each earthquake of magnitude 5 or more, days since the previous earthquake":

``` sql
WITH gaps AS (
    SELECT id, mag,
           day - lag(day) OVER (ORDER BY day, id) AS gap
    FROM quakes
)
SELECT id, mag, gap
FROM gaps
WHERE mag >= 5
ORDER BY id
```

|  id | mag |  gap |
|----:|----:|-----:|
|   1 | 5.2 | NULL |
|   2 | 6.4 |    1 |
|   3 | 5.6 |    0 |
|   4 | 5.6 |    4 |
|   6 | 5.0 |   15 |
|   8 | 5.0 |   21 |

They differ at earthquake 6: 24 days in the first, 15 in the second. In the first, `WHERE` drops earthquakes 5, 7 and 9 before `lag` runs, so earthquake 6's row before is earthquake 4, of 2020-01-11: 24 days. In the second, `lag` runs on all nine rows, and earthquake 6's row before is earthquake 5, of 2020-01-20, magnitude 4.9: 15 days. Earthquake 8 gets 21 both ways, from different rows: earthquake 6 in the first, earthquake 7 in the second, both of 2020-02-04. Both queries are right; the question decides which one is meant.

A filter on `lag`'s value has the same order to respect. `SELECT id FROM quakes WHERE day - lag(day) OVER (ORDER BY day, id) = 0` is refused: "Binder Error: WHERE clause cannot contain window functions!" Through a CTE, the gap is a column by the time `WHERE` reads it:

``` sql
WITH gaps AS (
    SELECT id, day - lag(day) OVER (ORDER BY day, id) AS gap
    FROM quakes
)
SELECT id
FROM gaps
WHERE gap = 0
```

It returns earthquakes 3 and 7, the two that share a day with the earthquake before.

## 3. Change and growth

### A change and a growth

Two numbers compare a row with the row before. The **change** is the difference, `x - lag(x)`. The **growth** is the change as a percent of the earlier value, `100 * (x - lag(x)) / lag(x)`. In symbols, the percent growth of row $t$ on the row before is

$$
100 \cdot \frac{x_t - x_{t-1}}{x_{t-1}},
$$

undefined on the first row, which has no row before. In SQL the first row's change and growth are `NULL`, not 0: `lag(x)` is `NULL` there, and arithmetic with a `NULL` gives `NULL`. Since the growth divides by the earlier value, the same change, other than 0, is a larger percent, up or down, from a smaller positive base.

The toy's months, each beside the month before:

``` sql
WITH months AS (
    SELECT month, count(*) AS events
    FROM quakes
    GROUP BY month
)
SELECT month, events,
       lag(events) OVER (ORDER BY month) AS before,
       events - lag(events) OVER (ORDER BY month) AS change,
       round(100 * (events - lag(events) OVER (ORDER BY month))
             / lag(events) OVER (ORDER BY month), 1) AS pct
FROM months
ORDER BY month
```

| month   | events | before | change |   pct |
|---------|-------:|-------:|-------:|------:|
| 2020-01 |      5 |   NULL |   NULL |  NULL |
| 2020-02 |      3 |      5 |     -2 | -40.0 |
| 2020-03 |      1 |      3 |     -2 | -66.7 |

By hand, February's and March's growth:

$$
\begin{aligned}
100 \cdot \frac{3 - 5}{5} &= -40.0\\[6pt]
100 \cdot \frac{1 - 3}{3} &\approx -66.7
\end{aligned}
$$

One change, $-2$, twice; two growths, since the base shrank from 5 to 3.

Step 4 of the lab runs the query on the catalog, without the `change` column:

``` python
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

``` text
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
```

December 2019 has no month before: `None`, Python's `NULL`. January's 1826.1 is $100 \cdot (2215 - 115) / 115$, rounded to one decimal: the hook's number, computed right. What that January figure compares is Exercise 1 of the lab.

### The same quarter a year before

`lag` counts rows, not periods. A toy bookshop shows what that does: `books(year, quarter, units)`, the units sold each quarter. The third quarter, back to school, is each year's busiest, and 2024's second quarter has no row: its records were lost.

| year | quarter | units |
|-----:|--------:|------:|
| 2023 |       1 |    40 |
| 2023 |       2 |    30 |
| 2023 |       3 |    90 |
| 2023 |       4 |    50 |
| 2024 |       1 |    44 |
| 2024 |       3 |    99 |
| 2024 |       4 |    55 |

Each quarter beside the row before, with `lag(year)` and `lag(quarter)` to show which period that row is:

``` sql
SELECT year, quarter, units,
       lag(year) OVER (ORDER BY year, quarter) AS before_year,
       lag(quarter) OVER (ORDER BY year, quarter) AS before_quarter,
       round(100 * (units - lag(units) OVER (ORDER BY year, quarter))
             / lag(units) OVER (ORDER BY year, quarter), 1) AS pct
FROM books
ORDER BY year, quarter
```

| year | quarter | units | before_year | before_quarter |   pct |
|-----:|--------:|------:|------------:|---------------:|------:|
| 2023 |       1 |    40 |        NULL |           NULL |  NULL |
| 2023 |       2 |    30 |        2023 |              1 | -25.0 |
| 2023 |       3 |    90 |        2023 |              2 | 200.0 |
| 2023 |       4 |    50 |        2023 |              3 | -44.4 |
| 2024 |       1 |    44 |        2023 |              4 | -12.0 |
| 2024 |       3 |    99 |        2024 |              1 | 125.0 |
| 2024 |       4 |    55 |        2024 |              3 | -44.4 |

Two things go wrong. The third quarter leaps every year (200.0 and 125.0) and the fourth falls: the season, not the shop. And 2024's third quarter is compared with 2024's first, since the second has no row: `before_quarter` shows it. Where a period has no row, the row after it compares with an earlier period.

For a season that repeats, compare each quarter with the same quarter a year before: year over year. Partition by the quarter, order by the year:

``` sql
SELECT year, quarter, units,
       lag(units) OVER (PARTITION BY quarter ORDER BY year) AS year_before,
       round(100 * (units - lag(units) OVER (PARTITION BY quarter ORDER BY year))
             / lag(units) OVER (PARTITION BY quarter ORDER BY year), 1) AS pct
FROM books
ORDER BY year, quarter
```

| year | quarter | units | year_before |  pct |
|-----:|--------:|------:|------------:|-----:|
| 2023 |       1 |    40 |        NULL | NULL |
| 2023 |       2 |    30 |        NULL | NULL |
| 2023 |       3 |    90 |        NULL | NULL |
| 2023 |       4 |    50 |        NULL | NULL |
| 2024 |       1 |    44 |          40 | 10.0 |
| 2024 |       3 |    99 |          90 | 10.0 |
| 2024 |       4 |    55 |          50 | 10.0 |

Each partition holds one quarter, so a missing row of another quarter does not move it: 2024's third quarter is compared with 2023's third, $100 \cdot (99 - 90) / 90 = 10.0$. The first year is all `NULL`: it has no year before. With the season aside, the shop grew 10.0 percent in each quarter of 2024 that has a row. `lag(year)` over the same window shows the year each row was compared with, 2023 for each row of 2024.

Why not four rows back, `lag(units, 4) OVER (ORDER BY year, quarter)`? On 2024's rows:

| year | quarter | four_back |   pct |
|-----:|--------:|----------:|------:|
| 2024 |       1 |        40 |  10.0 |
| 2024 |       3 |        30 | 230.0 |
| 2024 |       4 |        90 | -38.9 |

Right for 2024's first quarter, which comes before the missing row: four rows back is 2023's first quarter. Wrong after it: four rows back from 2024's third quarter is 2023's second (30 units, 230.0 percent), and from 2024's fourth, 2023's third. `lag(x, 4)` is a year back only when none of the rows between is missing.

## 4. Moving averages

### A frame of rows: the moving average

An aggregate with `ORDER BY` in its window runs over a part of the window; the rows it runs over are its **frame**. `ROWS BETWEEN k PRECEDING AND CURRENT ROW` makes the frame the current row and the `k` rows before it in the window's order, so `avg(x) OVER (ORDER BY d ROWS BETWEEN k PRECEDING AND CURRENT ROW)` is a moving average of `k + 1` rows. The first `k` rows of a window have shorter frames, and their averages are over the rows there are. Numbering the rows from 1 in the window's order, a moving average of $k + 1$ rows on row $t$ averages the rows of its frame,

$$
\frac{1}{m} \sum_{s=t-m+1}^{t} x_s, \qquad m = \min(k + 1,\ t)\ \text{rows}.
$$

On the toy's `days`, a moving average of 3 rows ($k = 2$), with `count(*)` over the same frame to show how many rows each average took:

``` sql
SELECT day, events,
       count(*) OVER (ORDER BY day
           ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rows_in,
       round(avg(events) OVER (ORDER BY day
           ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS avg3
FROM days
ORDER BY day
```

| day        | events | rows_in | avg3 |
|------------|-------:|--------:|-----:|
| 2020-01-06 |      1 |       1 | 1.00 |
| 2020-01-07 |      2 |       2 | 1.50 |
| 2020-01-11 |      1 |       3 | 1.33 |
| 2020-01-20 |      1 |       3 | 1.33 |
| 2020-02-04 |      2 |       3 | 1.33 |
| 2020-02-25 |      1 |       3 | 1.33 |
| 2020-03-10 |      1 |       3 | 1.33 |

By hand, the first three rows, with $m = \min(3, t)$:

$$
\begin{aligned}
\frac{1}{1} &= 1.00\\[6pt]
\frac{1 + 2}{2} &= 1.50\\[6pt]
\frac{1 + 2 + 1}{3} &\approx 1.33
\end{aligned}
$$

From the third row on, every frame holds three rows; on 2020-02-04 it is $(1 + 1 + 2) / 3 \approx 1.33$ again.

*Figure: The toy's days, one box a row: the day and its earthquakes. The shaded boxes are the frame of 2020-01-20, ROWS BETWEEN 2 PRECEDING AND CURRENT ROW.*

The frame of 2020-01-20 is its own row and the two rows before it, 2020-01-07 and 2020-01-11: three rows, which cover the 14 days from 2020-01-07 to 2020-01-20. `lag` reaches one row back, to 2020-01-11, and `lead` one row on, to 2020-02-04. Both count rows; section 4's next part asks what that does to days.

Lesson 13's running count had no frame written. With `ORDER BY` and no frame written, the frame runs from the first row to the current row and the rows tied with it; `ROWS UNBOUNDED PRECEDING` runs row by row. On the toy's first three earthquakes:

``` sql
SELECT id,
       count(*) OVER (ORDER BY day) AS n_default,
       count(*) OVER (ORDER BY day, id ROWS UNBOUNDED PRECEDING) AS n_rows
FROM quakes
ORDER BY id
LIMIT 3
```

|  id | n_default | n_rows |
|----:|----------:|-------:|
|   1 |         1 |      1 |
|   2 |         3 |      2 |
|   3 |         3 |      3 |

Earthquakes 2 and 3 share a day, so the default frame of earthquake 2 takes earthquake 3 too: 3. With `ROWS`, earthquake 2 counts itself and earthquake 1: 2. `ROWS` goes row by row in the window's order, so that order needs a tiebreaker (here `id`) to say which tied row comes first.

The two columns change two things at once, the frame and the order. With `ORDER BY day, id`, the default frame would count 1, 2, 3 as well, since no two rows tie in that order. The default frame takes the rows tied with the current row in the window's order; `ROWS` never does.

Step 3 of the lab puts two CTEs together on the catalog: `days` counts each day's earthquakes, and `smoothed` puts beside each day the change on the day before and the average of a week of rows.

``` python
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

``` text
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
```

The `WHERE` that keeps nine days is in the query that reads `smoothed`, after the window functions: 2020-01-04's `change` and `week_avg` still use the days before it. The swarm shows in both columns: the count leaps by 114 on 2020-01-06 and peaks at 207 on 2020-01-07, the day of the 6.4, while the week's average, from 38.6 on 2020-01-05, rises every day to 128.3 on 2020-01-12, after the peak too, since each frame still holds the busy days.

### Rows are not days: a calendar

`days` has one row for each day with an earthquake, so a frame of 3 rows covers 3 days only when no day between them is missing. On the toy, the days each full frame covers, from its first row's day to its last, both days included:

| day        | days covered |
|------------|-------------:|
| 2020-01-06 |         NULL |
| 2020-01-07 |         NULL |
| 2020-01-11 |            6 |
| 2020-01-20 |           14 |
| 2020-02-04 |           25 |
| 2020-02-25 |           37 |
| 2020-03-10 |           36 |

The first two rows have short frames (`NULL`); no full frame covers three days. 2020-01-11's frame runs from 2020-01-06, 6 days; 2020-02-25's from 2020-01-20, 37 days. `avg3` was the average of three days with an earthquake, not a 3-day average.

A **calendar** gives each day its row: one row for each day, made with `range(start, stop, step)`, which starts at `start` and stops before `stop`, as the interval $[a, b)$. A `LEFT JOIN` to the data keeps the days with no earthquake, and `count(q.id)` counts 0 on them, as in Lesson 11: `count(*)` would count the calendar's row. Then `lag` and the frame count days.

``` sql
WITH calendar AS (
    SELECT CAST(range AS DATE) AS day
    FROM range(DATE '2020-01-06', DATE '2020-01-12', INTERVAL 1 DAY)
),
per_day AS (
    SELECT c.day, count(q.id) AS events
    FROM calendar AS c
    LEFT JOIN quakes AS q ON q.day = c.day
    GROUP BY c.day
)
SELECT day, events,
       round(avg(events) OVER (ORDER BY day
           ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS avg3
FROM per_day
ORDER BY day
```

| day        | events | avg3 |
|------------|-------:|-----:|
| 2020-01-06 |      1 | 1.00 |
| 2020-01-07 |      2 | 1.50 |
| 2020-01-08 |      0 | 1.00 |
| 2020-01-09 |      0 | 0.67 |
| 2020-01-10 |      0 | 0.00 |
| 2020-01-11 |      1 | 0.33 |

The calendar holds 2020-01-06 to 2020-01-11: the stop, 2020-01-12, is not included. `CAST` makes each value a date. By hand, 2020-01-09's frame is 2020-01-07, 2020-01-08 and 2020-01-09, and 2020-01-11's is 2020-01-09 to 2020-01-11:

$$
\begin{aligned}
\frac{2 + 0 + 0}{3} &\approx 0.67\\[6pt]
\frac{0 + 0 + 1}{3} &\approx 0.33
\end{aligned}
$$

On 2020-01-11, the average over the table's rows is 1.33 and over the calendar 0.33. Two questions, two answers: "the average of the last three days with an earthquake" is the first, and "a 3-day average" is the calendar's.

## 5. Choosing a comparison

A change over time is a comparison, and the first decision is what "before" means: the row before, the period before, the same period a year before. Then come the partition, the order and the frame, and last what the first rows show. On the toys:

| Question | Comparison | The SQL | The first rows show |
|----|----|----|----|
| "Days since the earthquake before" | the row before | `lag(day) OVER (ORDER BY day, id)` | `NULL` (section 2) |
| "Each month's growth on the month before" | the period before, every month with a row | `lag(events) OVER (ORDER BY month)` | `NULL` (section 3) |
| "Has the bookshop grown, season aside?" | the same quarter a year before | `PARTITION BY quarter ORDER BY year` | a year of `NULL`s |
| "A 3-day average" | a calendar, then a frame | `ROWS BETWEEN 2 PRECEDING AND CURRENT ROW` | averages of fewer days |

The month before works on the toy because every month has a row; where a period can be missing, a calendar first. Periods of different lengths ask for another comparison: a month of 31 days beside one of 29, or a month with a few days of data, compares days as much as earthquakes; compare a rate per day, the count divided by the period's days. Exercise 1 of the lab asks it on the catalog. And whatever the comparison, say what the first rows show: a `NULL` means there was no period to compare with, not that nothing changed.

## Three more things

These three are to read, not to practise: each is here so you recognise it when you meet it.

**1. A subquery in `FROM`.** A query in parentheses where a table's name goes is a CTE written inside the query:

``` sql
SELECT id
FROM (SELECT id, day - lag(day) OVER (ORDER BY day, id) AS gap
      FROM quakes)
WHERE gap = 0
```

It returns earthquakes 3 and 7, as the CTE `gaps` did in section 2. These pages name steps with `WITH`, which reads top to bottom.

**2. `lag`'s third argument.** `lag(x, 1, 0)` gives 0 instead of `NULL` where there is no row before. On the toy's months it makes January a growth from 0:

``` sql
WITH months AS (
    SELECT month, count(*) AS events
    FROM quakes
    GROUP BY month
)
SELECT month,
       round(100 * (events - lag(events, 1, 0) OVER (ORDER BY month))
             / lag(events, 1, 0) OVER (ORDER BY month), 1) AS pct
FROM months
ORDER BY month
```

| month   |   pct |
|---------|------:|
| 2020-01 |   inf |
| 2020-02 | -40.0 |
| 2020-03 | -66.7 |

DuckDB 1.3 divides by the 0 and prints `inf`. A missing value is not a 0.

**3. A frame over days, `RANGE`.** `RANGE BETWEEN INTERVAL 2 DAYS PRECEDING AND CURRENT ROW` takes the rows of the last three days by their `day`, with no calendar:

``` sql
WITH framed AS (
    SELECT day,
           avg(events) OVER (ORDER BY day
               RANGE BETWEEN INTERVAL 2 DAYS PRECEDING AND CURRENT ROW) AS avg_rows,
           sum(events) OVER (ORDER BY day
               RANGE BETWEEN INTERVAL 2 DAYS PRECEDING AND CURRENT ROW)
               / 3 AS by_days
    FROM days
)
SELECT day, round(avg_rows, 2) AS avg_rows, round(by_days, 2) AS by_days
FROM framed
WHERE day = DATE '2020-01-11'
```

| day        | avg_rows | by_days |
|------------|---------:|--------:|
| 2020-01-11 |     1.00 |    0.33 |

On 2020-01-11 the frame holds the rows from 2020-01-09 on, and `days` has only 2020-01-11's. `avg` still divides by the rows there are (1.00); `sum(events) / 3` divides by the days (0.33), the calendar's answer.

## Common errors

1.  **"`lag` can go in `WHERE`."** DuckDB refuses it: "Binder Error: WHERE clause cannot contain window functions!" `WHERE` runs before the window functions. Take `lag` in a CTE and filter in the query that reads it (section 2).
2.  **"The CTE is still there in the next statement."** It is gone when its statement ends: "Catalog Error: Table with name per_day does not exist!" Do the steps in one statement, or make the result a table with `CREATE TABLE ... AS`.
3.  **"`lag` with no `PARTITION BY` gives each month's own row before."** It crosses into the month before. On the toy, `day - lag(day) OVER (ORDER BY day, id)` gives earthquake 6 a gap of 15, from January's earthquake 5, and earthquake 9 a gap of 14, from February's earthquake 8. With `PARTITION BY month`, both are `NULL`, each the first of its month.
4.  **"A 3-row moving average is always an average of three."** The first two rows of a window have shorter frames: on the toy's `days`, 1.00 is the average of one row and 1.50 of two. And three rows are three days only when no day between is missing (section 4).

## A frequent question

**"Why not pandas' `rolling`?"** pandas has the same tools. In the DataFrame's order, on a column with no missing value, `s.shift()` is `lag(x)` and `s.diff()` is `x - lag(x)`, both `NaN` on the first row; `s.rolling(k).mean()` is a moving average of `k` rows that gives `NaN` until `k` rows are there, while `s.rolling(k, min_periods=1).mean()` averages the rows there are, as SQL's frame does.

On the toy's `days`, made a DataFrame with `.df()` (Lesson 10), its rows in `day` order:

| day        | events | `events.shift()` | `events.rolling(3).mean()` | `avg3` |
|------------|-------:|-----------------:|---------------------------:|-------:|
| 2020-01-06 |      1 |              NaN |                        NaN |   1.00 |
| 2020-01-07 |      2 |              1.0 |                        NaN |   1.50 |
| 2020-01-11 |      1 |              2.0 |                       1.33 |   1.33 |
| 2020-01-20 |      1 |              1.0 |                       1.33 |   1.33 |
| 2020-02-04 |      2 |              1.0 |                       1.33 |   1.33 |
| 2020-02-25 |      1 |              2.0 |                       1.33 |   1.33 |
| 2020-03-10 |      1 |              1.0 |                       1.33 |   1.33 |

`shift()` gives 1.0, not 1: the `NaN` makes the column float. The first two rows of `rolling(3)` differ from SQL's `avg3`, which averages the rows there are; `rolling(3, min_periods=1)` would give 1.00 and 1.50 there too. And like SQL's `ROWS`, `rolling(3)` counts rows, not days. Use SQL where the tables are, pandas on a result already in memory. In pandas, name `min_periods`; either way, say what the first rows show. Step 5 of the lab does it on the catalog.

## Exercises

- In the lab, after its five steps, you have two tasks: *what the January figure compares* (Exercise 1 of the lab), where the 1826.1 percent meets the month it was compared with, and *a week of strong earthquakes* (Exercise 2 of the lab), where most days have no earthquake of magnitude 4 or more.
- In the exercises with solutions, on a small shop, some in boxes that run SQL in the page:
  - *The row before, by hand and in SQL* (Exercises 1 and 2): the quarter before, and `lag`, `lead` and two years by hand.
  - *A year before, and one statement* (Exercises 3 and 4): the same quarter a year before, and each category's best year in one statement.
  - *Moving averages, and what goes wrong* (Exercises 5 and 6): a year's moving average, and queries that are refused or wrong.
  - *Judging and choosing* (Exercises 7 and 8): true or false, and blood donors, where the comparison is yours to choose.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Common table expression (CTE)** | a step that one statement reads; a filter on a window function's value | `WITH name AS (SELECT ...) SELECT ... FROM name`; several separated by commas, each reading those before; `WHERE rk <= 3` in the query that reads it; gone when the statement ends, while `CREATE TABLE ... AS` stays |
| **lag, lead** | a row beside the row before or after | `lag(x) OVER (ORDER BY ...)`, `lead(x)`, `lag(x, k)`; `NULL` on the first row for `lag`, the last for `lead`, per partition with `PARTITION BY`; a tiebreaker ending in a key; a date minus a date is days, a timestamp minus a timestamp an interval |
| **lag after WHERE** | which rows can be the row before | `WHERE` in the query with `lag`: it chooses the rows before; `WHERE` in the query that reads the CTE: after `lag`, any row was the row before |
| **Change, percent growth, year over year** | a change over time | `x - lag(x)`; `100 * (x - lag(x)) / lag(x)`, `NULL` on the first row, not 0; the same quarter a year before: `lag(x) OVER (PARTITION BY quarter ORDER BY year)`; `lag(x, 4)` only with no row missing |
| **Frame, moving average** | an average of the last rows | `avg(x) OVER (ORDER BY d ROWS BETWEEN k PRECEDING AND CURRENT ROW)`: k + 1 rows, fewer on the first k; no frame written: first row to current row and its ties; `ROWS UNBOUNDED PRECEDING` row by row |
| **Calendar** | a frame or `lag` that must count periods | `range(start, stop, step)`, stop not included; `LEFT JOIN` the data; `count(q.id)` 0 on a period with no data |
| **shift, diff, rolling (pandas)** | the same on a DataFrame in memory | `s.shift()`, `s.diff()`: `NaN` on the first row; `s.rolling(k).mean()`: `NaN` until k rows; `min_periods=1` as SQL's frame |

## Key points

- A CTE names a step for one statement: `WITH ranked AS (...) SELECT ... FROM ranked WHERE rk = 1` filters on a window function's value in one statement, and `ranked` is gone when that statement ends.
- `lag(x)` is x on the row before in the window's order, `NULL` on the first row; the growth is `100 * (x - lag(x)) / lag(x)`; a moving average with `ROWS BETWEEN k PRECEDING AND CURRENT ROW` averages the rows of its frame, fewer on the first k rows.
- `lag` and a frame count rows, not periods: where a period has no row, the row before is an earlier period; show the period it compared with, compare the same period with `PARTITION BY` (a missing row of another period does not move it), or fill a calendar first.
- Choose the comparison from the question: the period before for a change, the same period a year before when a season repeats, a rate per day when periods differ in length; and say what the first rows show.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **The WITH clause:** DuckDB 1.3's WITH Clause, one CTE or several in a statement.
- **Every window function:** DuckDB 1.3's Window Functions, with `lag`, `lead` and the frames, `ROWS` and `RANGE`.
- **CTEs in PostgreSQL:** PostgreSQL 16's WITH Queries (Common Table Expressions), the same idea in another database.
- **The pandas side:** pandas 2.2's Series.rolling, its `window` and `min_periods`.

---
title: "Lab: DuckDB on Files: CSV and Parquet Queried in Place, Compared with PostgreSQL"
unit: "II"
lesson: 10
type: lab
tags: [DuckDB, in-process database, CSV, Parquet, row group, column chunk, footer, measurement, earthquakes, pandas]
difficulty: introductory
duration: "80 mins"
---

# Lab: DuckDB on Files: CSV and Parquet Queried in Place, Compared with PostgreSQL

**Goal:** query the earthquakes of 2020 as a CSV file where it lies, pass the results on to pandas and to a Parquet
file, read that file's footer to count what a question may need, measure the bytes each question reads from both
files, and see why one DuckDB database file serves one program at a time. This lab goes with the concept page
[DuckDB on Files: CSV and Parquet Queried in Place, Compared with PostgreSQL](l10_concept_duckdb_files.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 queries a CSV file in place, Step 2 passes results on to pandas and to a Parquet file, Step 3 reads the Parquet file's footer, Step 4 measures the bytes a question reads, Step 5 opens a database file from two programs, and the two exercises of *Your Turn* choose an order of the rows and a size of the groups. Before each cell that computes a count, write in a text cell what you expect it to print. Then run it. In class: the Setup and Steps 1 to 3. Steps 4 and 5 and the two exercises are for later.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u02_analytical/l10_lab_duckdb_files.ipynb)

## Setup

From Lesson 9 on, the labs call SQL from Python, with `duckdb.sql("...")`, and no longer with `%%sql` cells. The
reason is what comes after the query: a result goes on, to a pandas DataFrame, to a timer or to a file, and Python
holds it while it does ([section 1 of the concept page](l10_concept_duckdb_files.qmd)). There is nothing to install:
DuckDB and pandas are on Colab. The lab's files go in the folder `/tmp/quakes`, which goes with the session: in a new
session, run this cell again.

```python
import json
import subprocess
import sys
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
    rows.append({"id": event["id"], "time": p["time"], "mag": p["mag"],
                 "mag_type": p["magType"],
                 "depth_km": event["geometry"]["coordinates"][2],
                 "net": p["net"], "place": p["place"]})
quakes = pd.DataFrame(rows)
quakes["time"] = (pd.to_datetime(quakes["time"], unit="ms").dt.floor("s")
                  - pd.Timedelta(hours=4))          # Puerto Rico's clock
quakes.insert(2, "day", quakes["time"].dt.date)     # Puerto Rico's day

FOLDER = Path("/tmp/quakes")                        # this lab's files
FOLDER.mkdir(exist_ok=True)
quakes.to_csv(FOLDER / "quakes.csv", index=False)
print(len(quakes), "rows in /tmp/quakes/quakes.csv,",
      f"{(FOLDER / 'quakes.csv').stat().st_size:,} bytes")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
7088 rows in /tmp/quakes/quakes.csv, 677,358 bytes
~~~
</details>

The rows are built as in Lesson 9: Lesson 1's saved copy of the USGS catalog, each earthquake's time moved to Puerto
Rico's clock and its day taken from that time. This time they are written to a CSV file, and from here on the lab
reads the files, not the DataFrame, except where a Step says otherwise.
<!-- #endregion -->

## Step 1: A CSV file, queried in place

`duckdb.sql(...)` runs a query on a database in memory that DuckDB keeps for this notebook. A file is named by its
path, in quotes, after `FROM`: DuckDB reads it where it lies, with no table created and nothing loaded first.
`DESCRIBE` lists the columns of a result and their types; a CSV file holds only text, so these are the types DuckDB
guessed from it. `.fetchall()` gives the rows as a list of tuples, and `.df()` turns the result into a pandas
DataFrame.

```python
guessed = duckdb.sql("DESCRIBE SELECT * FROM '/tmp/quakes/quakes.csv'").fetchall()
for column in guessed:
    print(f"{column[0]:9} {column[1]}")             # a column, the type DuckDB guessed

busiest = duckdb.sql("""
    SELECT day, count(*) AS quakes
    FROM '/tmp/quakes/quakes.csv'
    GROUP BY day
    ORDER BY quakes DESC
    LIMIT 3""").df()                                # the result, as a pandas DataFrame
print(busiest)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
id        VARCHAR
time      TIMESTAMP
day       DATE
mag       DOUBLE
mag_type  VARCHAR
depth_km  DOUBLE
net       VARCHAR
place     VARCHAR
         day  quakes
0 2020-01-07     207
1 2020-01-11     170
2 2020-01-06     134
~~~
</details>

From text alone, DuckDB guessed a `TIMESTAMP` for `time`, a `DATE` for `day` and a `DOUBLE` for `mag` and `depth_km`;
the other four columns stay text, `VARCHAR`. The busiest day, 2020-01-07, had 207 earthquakes. The answer is a pandas
DataFrame, `busiest`, which the program keeps and can go on using.
<!-- #endregion -->

### Your part: a question of your own, and pandas' guess

**(a)** From the file, each net's earthquakes and their average magnitude, rounded to 2 decimals, ordered by net.
Predict in a text cell how many rows the answer has, then uncomment the cell and fill the blanks.

```python
# by_net = duckdb.sql("""
#     SELECT net, round(avg(mag), 2) AS average, count(*) AS quakes
#     FROM ____
#     GROUP BY ____
#     ORDER BY net""").df()
# print(by_net)
```

**(b)** pandas reads a CSV file too, and guesses as well. Predict which columns pandas leaves as text (`object`)
where DuckDB guessed another type, then run the cell.

```python
# print(pd.read_csv("/tmp/quakes/quakes.csv").dtypes)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
by_net = duckdb.sql("""
    SELECT net, round(avg(mag), 2) AS average, count(*) AS quakes
    FROM '/tmp/quakes/quakes.csv'
    GROUP BY net
    ORDER BY net""").df()
print(by_net)
print(pd.read_csv("/tmp/quakes/quakes.csv").dtypes)
~~~

~~~text
  net  average  quakes
0  pr     2.92    6450
1  us     2.90     638
id           object
time         object
day          object
mag         float64
mag_type     object
depth_km    float64
net          object
place        object
dtype: object
~~~
</details>

**(a)** Two nets: `pr`, with 6,450 earthquakes and an average magnitude of 2.92, and `us`, with 638 and 2.9. **(b)**
pandas leaves `time` and `day` as text, where DuckDB guessed a `TIMESTAMP` and a `DATE`: pandas keeps dates and times
as text unless it is told to read them. A CSV file stores no type, so each reader makes its own guess.
<!-- #endregion -->

## Step 2: Results go on: to pandas, to a file

`COPY (query) TO 'file' (FORMAT parquet)` writes a query's result to a Parquet file, a file that stores a table by
columns. `ROW_GROUP_SIZE 2048` cuts its rows into groups of 2,048: DuckDB's default, 122,880 rows a group, would make
this file of 7,088 rows a single group, and Step 3 needs several. The last line compares the types stored in the
Parquet file with the ones DuckDB guessed for the CSV in Step 1.

```python
duckdb.sql("""
    COPY (SELECT * FROM '/tmp/quakes/quakes.csv')
    TO '/tmp/quakes/quakes.parquet' (FORMAT parquet, ROW_GROUP_SIZE 2048)""")
for name in ("quakes.csv", "quakes.parquet"):
    print(f"{name:15} {(FOLDER / name).stat().st_size:8,} bytes")
stored = duckdb.sql("DESCRIBE SELECT * FROM '/tmp/quakes/quakes.parquet'").fetchall()
print("types stored in the file, the same as guessed:",
      [c[:2] for c in stored] == [c[:2] for c in guessed])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
quakes.csv       677,358 bytes
quakes.parquet   173,970 bytes
types stored in the file, the same as guessed: True
~~~
</details>

The same rows take 173,970 bytes as a Parquet file against the CSV's 677,358, about a quarter, for this table. And
the Parquet file keeps its types: they are the ones DuckDB guessed, now written in the file, in its footer at the end
(Step 3), so no later reader has to guess them again.
<!-- #endregion -->

### Your part: one net to a file, and a DataFrame queried by its name

**(a)** Write the earthquakes of net `us`, from the CSV, to `/tmp/quakes/us.parquet`, with no `ROW_GROUP_SIZE`. Then
count its rows from that file, and print its bytes. Predict the count first.

```python
# duckdb.sql("""
#     COPY (SELECT * FROM '/tmp/quakes/quakes.csv' WHERE ____)
#     TO '/tmp/quakes/us.parquet' (FORMAT parquet)""")
# print("rows:", duckdb.sql("SELECT count(*) FROM ____").fetchone()[0])
# print(f"bytes: {(FOLDER / 'us.parquet').stat().st_size:,}")
```

**(b)** DuckDB also queries a pandas DataFrame by its variable's name. From the DataFrame `quakes`, the latest day of
an earthquake of magnitude 6 or more.

```python
# print("the latest day of magnitude 6 or more:",
#       duckdb.sql("SELECT ____ FROM quakes WHERE ____").fetchone()[0])
```

**(c)** In a text cell: why does a program that reads `us.parquet` not have to guess its types?

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
duckdb.sql("""
    COPY (SELECT * FROM '/tmp/quakes/quakes.csv' WHERE net = 'us')
    TO '/tmp/quakes/us.parquet' (FORMAT parquet)""")
print("rows:", duckdb.sql("SELECT count(*) FROM '/tmp/quakes/us.parquet'").fetchone()[0])
print(f"bytes: {(FOLDER / 'us.parquet').stat().st_size:,}")
print("the latest day of magnitude 6 or more:",
      duckdb.sql("SELECT max(day) FROM quakes WHERE mag >= 6").fetchone()[0])
~~~

~~~text
rows: 638
bytes: 20,766
the latest day of magnitude 6 or more: 2020-01-07
~~~
</details>

**(a)** 638 rows, the same count as Step 1 (a) gave for net `us`, in 20,766 bytes. **(b)** 2020-01-07: here the
query read no file; `FROM quakes` named the DataFrame that the Setup built. **(c)** The file's footer stores the
column types, as the last line of the cell before showed: whoever reads the file reads its types with it.
<!-- #endregion -->

## Step 3: Inside a Parquet file

A Parquet file cuts its rows into row groups, and inside each group it stores each column's values together, a column
chunk. The footer, at the end of the file, records the columns' types and, for every chunk, where it starts, its
bytes, and the minimum and maximum of its values. `parquet_metadata` reads the footer and gives one row a chunk. DuckDB numbers the groups from
0, as `parquet_metadata` prints them. The saved copy lists the newest earthquakes first, so group 0 holds the latest
days, and a day can lie across two groups.

```python
footer = duckdb.sql("""
    SELECT row_group_id, row_group_num_rows, stats_min, stats_max
    FROM parquet_metadata('/tmp/quakes/quakes.parquet')
    WHERE path_in_schema = 'day'
    ORDER BY row_group_id""").fetchall()
for group, n, first, last in footer:
    print(f"group {group}: {n:5,} rows, day from {first} to {last}")

chunks = duckdb.sql("""
    SELECT path_in_schema, sum(total_compressed_size) AS bytes
    FROM parquet_metadata('/tmp/quakes/quakes.parquet')
    GROUP BY path_in_schema
    ORDER BY min(column_id)""").fetchall()
for name, size in chunks:
    print(f"{name:9} {size:7,} bytes in 4 chunks")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
group 0: 2,048 rows, day from 2020-06-16 to 2020-12-31
group 1: 2,048 rows, day from 2020-02-24 to 2020-06-16
group 2: 2,048 rows, day from 2020-01-10 to 2020-02-24
group 3:   944 rows, day from 2019-12-28 to 2020-01-10
id         33,906 bytes in 4 chunks
time       49,023 bytes in 4 chunks
day         2,967 bytes in 4 chunks
mag        18,155 bytes in 4 chunks
mag_type    1,662 bytes in 4 chunks
depth_km    8,109 bytes in 4 chunks
net         1,067 bytes in 4 chunks
place      54,991 bytes in 4 chunks
~~~
</details>

Four groups: three of 2,048 rows and a last one with the rest, 944. Their days follow the saved copy's order, newest
first, and 2020-06-16 is both group 0's earliest day and group 1's latest: that day lies across the two groups. With
8 columns in each of 4 groups, the file holds 32 chunks. `place` takes the most bytes, 54,991, and `net` the fewest,
1,067: its values repeat, and Lesson 9 showed what a column of repeated values compresses to.
<!-- #endregion -->

### Your part: ranges, the chunks a question may need, and the rows

**(a)** Complete the query, so that it gives `mag`'s and `id`'s minimum and maximum in each group.

```python
# ranges = duckdb.sql("""
#     SELECT path_in_schema, row_group_id, stats_min, stats_max
#     FROM parquet_metadata('/tmp/quakes/quakes.parquet')
#     WHERE ____
#     ORDER BY path_in_schema DESC, row_group_id""").fetchall()
# for name, group, low, high in ranges:
#     print(f"{name:3} group {group}: from {low} to {high}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
ranges = duckdb.sql("""
    SELECT path_in_schema, row_group_id, stats_min, stats_max
    FROM parquet_metadata('/tmp/quakes/quakes.parquet')
    WHERE path_in_schema IN ('mag', 'id')
    ORDER BY path_in_schema DESC, row_group_id""").fetchall()
for name, group, low, high in ranges:
    print(f"{name:3} group {group}: from {low} to {high}")
~~~

~~~text
mag group 0: from 2.5 to 5.3
mag group 1: from 2.5 to 5.4
mag group 2: from 2.5 to 5.9
mag group 3: from 2.5 to 6.4
id  group 0: from pr.2020302017 to us7000d0gl
id  group 1: from pr.2020091006 to us70009kgq
id  group 2: from pr.2020016023 to usa0006cvx
id  group 3: from pr2019362001 to usa0006cfa
~~~
</details>

Every group's magnitudes start at 2.5; only their maximum differs. The `id` ranges are text, compared letter by
letter: each runs from a `pr` code to a `us` code. In this ordering `.` comes before the digits, so `pr.2020...` sorts
before `pr2019...`.
<!-- #endregion -->

**(b)** For four questions, count by hand, from the footer only, the groups whose minimum and maximum cannot rule the
question out, and the chunks those groups may need: the chunks of the columns the question names, its filter's column
included. Write your counts in a text cell before any check.

| Question | Columns it names |
|---|---|
| how many on 2020-06-16 | `day` |
| how many of magnitude 5 or more | `mag` |
| how many of magnitude 6 or more | `mag` |
| everything about pr2020007007 | all 8 |

<!-- #region -->
<details><summary>Solution</summary>

| Question | Groups | Chunks |
|---|---|---|
| how many on 2020-06-16 | 0 and 1 | 2 |
| how many of magnitude 5 or more | 0 to 3 | 4 |
| how many of magnitude 6 or more | 3 | 1 |
| everything about pr2020007007 | 0 to 3 | 32 |

2020-06-16 falls in the `day` range of groups 0 and 1 only: one `day` chunk in each. Every group's maximum
magnitude, 5.3 to 6.4, reaches 5, so no group is ruled out; only group 3's, 6.4, reaches 6. And every group's `id`
range, from (a), holds pr2020007007, so its one row leaves in every chunk of the file: 8 columns in 4 groups.
</details>
<!-- #endregion -->

**(c)** The bytes of (b)'s chunks for the first question, from `parquet_metadata`.

```python
# june16 = duckdb.sql("""
#     SELECT sum(total_compressed_size)
#     FROM parquet_metadata('/tmp/quakes/quakes.parquet')
#     WHERE path_in_schema = 'day' AND row_group_id IN (____)""").fetchone()[0]
# print(f"day's chunks in groups 0 and 1: {june16:,} bytes")
```

**(d)** Answer the four questions from the Parquet file, then check (b) against the rows.

```python
# print("on 2020-06-16:", duckdb.sql("""
#     SELECT count(*) FROM '/tmp/quakes/quakes.parquet'
#     WHERE ____""").fetchone()[0])
# print("magnitude 5 or more:", duckdb.sql("""
#     SELECT count(*) FROM '/tmp/quakes/quakes.parquet'
#     WHERE ____""").fetchone()[0])
# print("magnitude 6 or more:", duckdb.sql("""
#     SELECT count(*) FROM '/tmp/quakes/quakes.parquet'
#     WHERE ____""").fetchone()[0])
# print("rows about pr2020007007:", len(duckdb.sql("""
#     SELECT * FROM '/tmp/quakes/quakes.parquet'
#     WHERE ____""").fetchall()))
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
june16 = duckdb.sql("""
    SELECT sum(total_compressed_size)
    FROM parquet_metadata('/tmp/quakes/quakes.parquet')
    WHERE path_in_schema = 'day' AND row_group_id IN (0, 1)""").fetchone()[0]
print(f"day's chunks in groups 0 and 1: {june16:,} bytes")
print("on 2020-06-16:", duckdb.sql("""
    SELECT count(*) FROM '/tmp/quakes/quakes.parquet'
    WHERE day = DATE '2020-06-16'""").fetchone()[0])
print("magnitude 5 or more:", duckdb.sql("""
    SELECT count(*) FROM '/tmp/quakes/quakes.parquet'
    WHERE mag >= 5""").fetchone()[0])
print("magnitude 6 or more:", duckdb.sql("""
    SELECT count(*) FROM '/tmp/quakes/quakes.parquet'
    WHERE mag >= 6""").fetchone()[0])
print("rows about pr2020007007:", len(duckdb.sql("""
    SELECT * FROM '/tmp/quakes/quakes.parquet'
    WHERE id = 'pr2020007007'""").fetchall()))
~~~

~~~text
day's chunks in groups 0 and 1: 2,498 bytes
on 2020-06-16: 12
magnitude 5 or more: 15
magnitude 6 or more: 1
rows about pr2020007007: 1
~~~
</details>

**(c)** The two `day` chunks hold 2,498 bytes. **(d)** 12, 15, 1 and 1 rows. The rows agree with (b): the 12
earthquakes of 2020-06-16 lie in both groups 0 and 1, and the single one of magnitude 6 or more is in group 3. A
group's maximum is the value of one of its rows, so each of the four groups holds an earthquake of magnitude 5 or
more. The footer counts what a question may need; one row, as for pr2020007007, can still leave every chunk in.
<!-- #endregion -->

## Step 4: Bytes read, measured

Step 3 counted the chunks a question may need. This Step measures what DuckDB reads. Linux counts the bytes each
program reads from files: the file `/proc/self/io`, on its line `rchar`. `bytes_read` runs a query on a fresh
connection three times and keeps the least of the three counts. The table prints kB, thousands of bytes (1 kB is
1,000 bytes), rounded. Each question is asked of both files, so each number has its control: the same question on the
other file. The last line checks that both files give the same averages.

```python
def read_so_far():
    """Bytes this program has read from files so far, as Linux counts them."""
    for line in Path("/proc/self/io").read_text().splitlines():
        if line.startswith("rchar:"):
            return int(line.split()[1])

def bytes_read(sql):
    """Bytes read while DuckDB answers sql: three runs, the least kept."""
    counts = []
    for _ in range(3):
        con = duckdb.connect()                      # nothing kept from an earlier run
        before = read_so_far()
        con.sql(sql).fetchall()
        counts.append(read_so_far() - before)
        con.close()
    return min(counts)

QUESTIONS = {
    "every column": ("SELECT * FROM '/tmp/quakes/quakes.csv'",
                     "SELECT * FROM '/tmp/quakes/quakes.parquet'"),
    "the average magnitude": ("SELECT avg(mag) FROM '/tmp/quakes/quakes.csv'",
                              "SELECT avg(mag) FROM '/tmp/quakes/quakes.parquet'"),
    "the same, on January 7": (
        "SELECT avg(mag) FROM '/tmp/quakes/quakes.csv' WHERE day = DATE '2020-01-07'",
        "SELECT avg(mag) FROM '/tmp/quakes/quakes.parquet' WHERE day = DATE '2020-01-07'"),
}
print(f"{'kB read':24} {'CSV':>6} {'Parquet':>8}")
for question, (on_csv, on_parquet) in QUESTIONS.items():
    print(f"{question:24} {bytes_read(on_csv) / 1000:6,.0f} {bytes_read(on_parquet) / 1000:8,.0f}")
same = all(round(duckdb.sql(a).fetchone()[0], 6) == round(duckdb.sql(b).fetchone()[0], 6)
           for a, b in list(QUESTIONS.values())[1:])
print("the same averages from both files, rounded:", same)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
kB read                     CSV  Parquet
every column              1,355      184
the average magnitude     1,355       25
the same, on January 7    1,355        9
the same averages from both files, rounded: True
~~~
</details>

The CSV costs 1,355 kB for each of the three questions: one column or all of them, every row or one day's, it is read
whole. The Parquet file costs 184 kB for every column, 25 kB for `mag` alone, and 9 kB for January 7, a day that
only group 3's range of days can hold. Both files gave the same averages: the two numbers of each row answer the same
question.
<!-- #endregion -->

A CSV file of 677 kB, read for 1,355 kB: DuckDB read it twice. The next cell turns the guessing off.

`auto_detect = false` tells `read_csv` not to guess, and the cell gives the columns and their types itself. It also
measures `count(*)` on the Parquet file, a question that names no column.

```python
once = bytes_read("""
    SELECT avg(mag) FROM read_csv('/tmp/quakes/quakes.csv', auto_detect = false,
        header = true, columns = {'id': 'VARCHAR', 'time': 'TIMESTAMP',
        'day': 'DATE', 'mag': 'DOUBLE', 'mag_type': 'VARCHAR',
        'depth_km': 'DOUBLE', 'net': 'VARCHAR', 'place': 'VARCHAR'})""")
print(f"the average magnitude, the CSV's columns given: {once / 1000:6,.0f} kB")
no_column = bytes_read("SELECT count(*) FROM '/tmp/quakes/quakes.parquet'")
print(f"count(*), from the Parquet file:                {no_column / 1000:6,.0f} kB")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
the average magnitude, the CSV's columns given:    677 kB
count(*), from the Parquet file:                     6 kB
~~~
</details>

With the guessing off, DuckDB reads the CSV once, 677 kB, the file's size: the guess cost the second read. On the
Parquet file, `count(*)`, which names no column, reads 6 kB; the average magnitude's 25 kB are about those 6 kB plus
`mag`'s 18,155 bytes in its four chunks, from Step 3.
<!-- #endregion -->

### Your part: two of Step 3's questions, measured

**(a)** Predict, then measure on both files: everything about pr2020007007, and how many of magnitude 6 or more.

```python
# on_csv = "SELECT * FROM '/tmp/quakes/quakes.csv' WHERE id = 'pr2020007007'"
# on_parquet = ____
# print(f"{'pr2020007007':20} {bytes_read(on_csv) / 1000:6,.0f}",
#       f"{bytes_read(on_parquet) / 1000:8,.0f}")
# print("the same answer from both files:",
#       duckdb.sql(on_csv).fetchall() == duckdb.sql(on_parquet).fetchall())
# on_csv = ____
# on_parquet = "SELECT count(*) FROM '/tmp/quakes/quakes.parquet' WHERE mag >= 6"
# print(f"{'magnitude 6 or more':20} {bytes_read(on_csv) / 1000:6,.0f}",
#       f"{bytes_read(on_parquet) / 1000:8,.0f}")
# print("the same answer from both files:",
#       duckdb.sql(on_csv).fetchall() == duckdb.sql(on_parquet).fetchall())
```

**(b)** Step 3 (b) left every chunk in for pr2020007007: each group's `id` range holds it (Step 3 (a)). Step 3's
column bytes add up to 169,880 bytes for the 32 chunks. Compare (a)'s first Parquet number with that.

**(c)** In a text cell: what does this measurement show, what is its control, and what does it not show?

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
on_csv = "SELECT * FROM '/tmp/quakes/quakes.csv' WHERE id = 'pr2020007007'"
on_parquet = "SELECT * FROM '/tmp/quakes/quakes.parquet' WHERE id = 'pr2020007007'"
print(f"{'pr2020007007':20} {bytes_read(on_csv) / 1000:6,.0f}",
      f"{bytes_read(on_parquet) / 1000:8,.0f}")
print("the same answer from both files:",
      duckdb.sql(on_csv).fetchall() == duckdb.sql(on_parquet).fetchall())
on_csv = "SELECT count(*) FROM '/tmp/quakes/quakes.csv' WHERE mag >= 6"
on_parquet = "SELECT count(*) FROM '/tmp/quakes/quakes.parquet' WHERE mag >= 6"
print(f"{'magnitude 6 or more':20} {bytes_read(on_csv) / 1000:6,.0f}",
      f"{bytes_read(on_parquet) / 1000:8,.0f}")
print("the same answer from both files:",
      duckdb.sql(on_csv).fetchall() == duckdb.sql(on_parquet).fetchall())
~~~

~~~text
pr2020007007          1,355       61
the same answer from both files: True
magnitude 6 or more   1,355        9
the same answer from both files: True
~~~
</details>

**(a)** 1,355 kB from the CSV for both; from the Parquet file, 61 kB for pr2020007007 and 9 kB for magnitude 6 or
more, the question whose filter left one group in. **(b)** 61 kB is far less than the 169,880 bytes of the chunks the
footer left in, about a third: DuckDB did not read them all (how is beyond this lesson). The count from the footer
says which chunks a question may need; the measurement says what DuckDB read. **(c)** It shows the bytes this program
read for these questions, from these two files, with DuckDB 1.3.2. Its control is the same question on the other
file, and the `True` printed after each measurement shows that the two files gave the same answer. It does not show
a time, nor PostgreSQL, nor a large file.
<!-- #endregion -->

## Step 5: One program at a time

`CREATE OR REPLACE TABLE ... AS SELECT` fills a table from the Parquet file, in a database file of DuckDB's own, as
in Lesson 9. `subprocess.run` then starts another Python program, `SECOND`, which tries to open the same file while
this notebook has it open. `read_only=True` asks only to read: the cell makes `SECOND` a reader,
keeping the program that would write in `WRITER`, and then restores it.

```python
db = duckdb.connect("/tmp/quakes/quakes.duckdb")    # a database in a file, open here
db.sql("CREATE OR REPLACE TABLE quakes AS SELECT * FROM '/tmp/quakes/quakes.parquet'")

SECOND = """import duckdb
db = duckdb.connect('/tmp/quakes/quakes.duckdb')
print(db.sql('SELECT count(*) FROM quakes').fetchone()[0], 'rows')"""

def second_program():
    """Run SECOND as another program; tell what happened to it."""
    other = subprocess.run([sys.executable, "-c", SECOND], capture_output=True, text=True)
    if other.returncode == 0:
        return "opened it, " + other.stdout.strip()
    if "Could not set lock on file" in other.stderr:
        return "refused\n    (Could not set lock on file)"
    return "failed"

print("while this notebook has it open, a second program:", second_program())
WRITER = SECOND                                     # SECOND made a reader, then restored
SECOND = WRITER.replace("quakes.duckdb')", "quakes.duckdb', read_only=True)")
print("and one that asks only to read:", second_program())
SECOND = WRITER
db.close()
print("after db.close(), a second program:", second_program())
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
while this notebook has it open, a second program: refused
    (Could not set lock on file)
and one that asks only to read: refused
    (Could not set lock on file)
after db.close(), a second program: opened it, 7088 rows
~~~
</details>

While this notebook has the file open to write, a second program is refused it, even one that asks only to read. Once
the notebook closes it, the second program opens it and counts the 7,088 rows. DuckDB runs inside the program that
opened the file; there is no server between the two programs.
<!-- #endregion -->

### Your part: two sessions, two programs, two readers

**(a)** In a text cell: in Lesson 8 two sessions changed the university at once. Why can PostgreSQL allow that, when
DuckDB refuses the second program?

**(b)** Open the file here with `read_only=True`. Then run `second_program()` with `SECOND` made a reader, as in the
cell, and again with `SECOND` restored to `WRITER`. Predict each answer, run, and close the file.

```python
# db = duckdb.connect("/tmp/quakes/quakes.duckdb", read_only=____)
# SECOND = WRITER.replace("quakes.duckdb')", "quakes.duckdb', read_only=True)")
# print("this notebook reads, and a second reader:", second_program())
# SECOND = ____
# print("this notebook reads, and a second writer:", second_program())
# db.close()
```

**(c)** In a text cell: which of Lesson 1's jobs does this rule out for one DuckDB file?

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
db = duckdb.connect("/tmp/quakes/quakes.duckdb", read_only=True)
SECOND = WRITER.replace("quakes.duckdb')", "quakes.duckdb', read_only=True)")
print("this notebook reads, and a second reader:", second_program())
SECOND = WRITER
print("this notebook reads, and a second writer:", second_program())
db.close()
~~~

~~~text
this notebook reads, and a second reader: opened it, 7088 rows
this notebook reads, and a second writer: refused
    (Could not set lock on file)
~~~
</details>

**(a)** PostgreSQL's sessions all go through one server, which coordinates them: Lesson 8's locks. DuckDB runs inside
each program, so nothing would coordinate two programs writing one file, and it refuses the second. **(b)** Two
readers share the file; a program that would write is refused while a reader has it. **(c)** The transactional jobs:
recording and correcting earthquakes, or enrolling students, from several programs at once.
<!-- #endregion -->

## Your Turn

### Exercise 1: Which order to write

Write `/tmp/quakes/by_mag.parquet` from the CSV, its rows ordered by `mag`, then `time`, in groups of 2,048 rows.
**(a)** Print each group's `mag` and `day` ranges from its footer. **(b)** For two questions, January 7's average
magnitude and how many of magnitude 5 or more, count the groups the footer cannot rule out, in `quakes.parquet` and in
`by_mag.parquet`. **(c)** Measure both questions on both files with `bytes_read`. **(d)** A dashboard asks each
morning about one day, and once a month about the earthquakes of magnitude 5 or more. Which file should it keep, and
what does that choice cost?

```python
# TODO: (a) write by_mag.parquet and print its footer's ranges;
# (c) measure the two questions on both Parquet files
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
duckdb.sql("""
    COPY (SELECT * FROM '/tmp/quakes/quakes.csv' ORDER BY mag, time)
    TO '/tmp/quakes/by_mag.parquet' (FORMAT parquet, ROW_GROUP_SIZE 2048)""")
ranges = duckdb.sql("""
    SELECT row_group_id, row_group_num_rows, path_in_schema, stats_min, stats_max
    FROM parquet_metadata('/tmp/quakes/by_mag.parquet')
    WHERE path_in_schema IN ('mag', 'day')
    ORDER BY row_group_id, path_in_schema DESC""").fetchall()
for group, n, name, low, high in ranges:
    print(f"group {group}: {n:5,} rows, {name:3} from {low} to {high}")

on_time = "SELECT avg(mag) FROM '/tmp/quakes/quakes.parquet' WHERE day = DATE '2020-01-07'"
on_mag = "SELECT avg(mag) FROM '/tmp/quakes/by_mag.parquet' WHERE day = DATE '2020-01-07'"
print(f"{'kB read':20} {'quakes':>6} {'by_mag':>8}")
print(f"{'on January 7':20} {bytes_read(on_time) / 1000:6,.0f}",
      f"{bytes_read(on_mag) / 1000:8,.0f}")
on_time = "SELECT count(*) FROM '/tmp/quakes/quakes.parquet' WHERE mag >= 5"
on_mag = "SELECT count(*) FROM '/tmp/quakes/by_mag.parquet' WHERE mag >= 5"
print(f"{'magnitude 5 or more':20} {bytes_read(on_time) / 1000:6,.0f}",
      f"{bytes_read(on_mag) / 1000:8,.0f}")
~~~

~~~text
group 0: 2,048 rows, mag from 2.5 to 2.67
group 0: 2,048 rows, day from 2019-12-28 to 2020-12-31
group 1: 2,048 rows, mag from 2.67 to 2.89
group 1: 2,048 rows, day from 2019-12-28 to 2020-12-30
group 2: 2,048 rows, mag from 2.89 to 3.31
group 2: 2,048 rows, day from 2019-12-28 to 2020-12-31
group 3:   944 rows, mag from 3.31 to 6.4
group 3:   944 rows, day from 2019-12-28 to 2020-12-31
kB read              quakes   by_mag
on January 7              9       25
magnitude 5 or more      25        7
~~~
</details>

**(a)** Ordered by magnitude, each group holds a narrow band of magnitudes, from 2.5 to 2.67 in group 0 up to 3.31 to
6.4 in group 3, and every group's days span the year:

| Group | `day` minimum | `day` maximum |
|---|---|---|
| 0 | 2019-12-28 | 2020-12-31 |
| 1 | 2019-12-28 | 2020-12-30 |
| 2 | 2019-12-28 | 2020-12-31 |
| 3 | 2019-12-28 | 2020-12-31 |

**(b)** In `quakes.parquet`, only group 3 can hold January 7; in `by_mag.parquet`, only group 3 can hold a magnitude
of 5 or more.

| Question | Groups in `quakes.parquet` | Groups in `by_mag.parquet` |
|---|---|---|
| on January 7 | 1 | 4 |
| magnitude 5 or more | 4 | 1 |

**(c)** Each file reads less for the filter on its own order: 9 kB against 25 for January 7, 7 kB against 25 for
magnitude 5 or more. **(d)** `quakes.parquet`, in order of time. A day lies in at most two of its four groups, so the
daily question skips at least two (three for January 7). The cost is the monthly question: every group's maximum
magnitude is 5.3 or more, so it reads every `mag` chunk, 25 kB where `by_mag.parquet` reads 7.
<!-- #endregion -->

### Exercise 2: One group or four

Write `/tmp/quakes/one_group.parquet` from the CSV with no `ROW_GROUP_SIZE`. **(a)** Compare its bytes with
`quakes.parquet`'s. **(b)** Measure the average magnitude and January 7's average magnitude on both files. **(c)** When
are small groups worth their bytes?

```python
# TODO: write one_group.parquet, print both files' bytes, and measure
# the two questions on both files
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
duckdb.sql("""
    COPY (SELECT * FROM '/tmp/quakes/quakes.csv')
    TO '/tmp/quakes/one_group.parquet' (FORMAT parquet)""")
for name in ("one_group.parquet", "quakes.parquet"):
    print(f"{name:18} {(FOLDER / name).stat().st_size:8,} bytes")

on_one = "SELECT avg(mag) FROM '/tmp/quakes/one_group.parquet'"
on_four = "SELECT avg(mag) FROM '/tmp/quakes/quakes.parquet'"
print(f"{'kB read':22} {'one':>6} {'four':>6}")
print(f"{'the average magnitude':22} {bytes_read(on_one) / 1000:6,.0f}",
      f"{bytes_read(on_four) / 1000:6,.0f}")
on_one = "SELECT avg(mag) FROM '/tmp/quakes/one_group.parquet' WHERE day = DATE '2020-01-07'"
on_four = "SELECT avg(mag) FROM '/tmp/quakes/quakes.parquet' WHERE day = DATE '2020-01-07'"
print(f"{'on January 7':22} {bytes_read(on_one) / 1000:6,.0f}",
      f"{bytes_read(on_four) / 1000:6,.0f}")
~~~

~~~text
one_group.parquet   128,629 bytes
quakes.parquet      173,970 bytes
kB read                   one   four
the average magnitude      10     25
on January 7               14      9
~~~
</details>

**(a)** One group takes 128,629 bytes against the four groups' 173,970. `parquet_metadata`'s `encodings` column
shows where most of the difference lies: in `quakes.parquet`'s four groups DuckDB stored `mag` and `place` without a
dictionary (`PLAIN`), and in `one_group.parquet`'s single group with a dictionary (`RLE_DICTIONARY`, Lesson 9's dictionary encoding). The footer's
32 entries against 8 add little. Why DuckDB picks each chunk's encoding is beyond this lesson. **(b)** One group reads less for a
question on every row, 10 kB against 25, and more for one day, 14 kB against 9: it has no group to skip. **(c)** Where
the filters skip groups. On 7,088 rows the two files differ by 15 kB or less for these questions, so DuckDB's default
suits a file this small; the choice matters on large files, where Lesson 16 takes it up.
<!-- #endregion -->

## Summary

- DuckDB is an in-process database: imported into this notebook, it answered here, with no server to start or log in
  to. While this notebook had its database file open to write, a second program was refused it, even to read.
- It queried the CSV file where it lies, with no table created first, and guessed each column's type from the text:
  a `TIMESTAMP` for `time`, a `DATE` for `day`. pandas left both as text.
- From Python, `duckdb.sql(...)` returns a result the program keeps using: `.df()` made it a pandas DataFrame, and
  `COPY ... TO` wrote it to a Parquet file, 173,970 bytes against the CSV's 677,358 for this table.
- A Parquet file stores a table by columns, in row groups and column chunks, with a footer that records each chunk's
  bytes, minimum and maximum. From the footer, a question's chunks are counted: 2 for one day's count, 32 for
  everything about one earthquake.
- Measured beside its control, the same question on the other file: the CSV cost 1,355 kB for every question, the
  Parquet file 9 to 184 kB. The count from the footer says what a question may need; the measurement, what it read.
- Choose by who writes and who reads: PostgreSQL where many programs change the data at once, DuckDB for one
  program's questions over many rows, and a Parquet file in the order its filters need.

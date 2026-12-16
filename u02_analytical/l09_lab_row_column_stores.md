---
title: "Lab: Row Stores and Column Stores: Storage Layouts, Compression and Vectorized Execution"
unit: "II"
lesson: 9
type: lab
tags: [row store, column store, page, compression, dictionary encoding, run-length encoding, vectorized execution, measurement, earthquakes, DuckDB, pandas]
difficulty: introductory
duration: "80 mins"
---

# Lab: Row Stores and Column Stores: Storage Layouts, Compression and Vectorized Execution

**Goal:** write the earthquakes of 2020 in two layouts, a row file and a file for each column, count the pages each
question reads in each, compress the columns, count their runs in three orders of the rows, and measure a row at a
time against a column at once. This lab goes with the concept page
[Row Stores and Column Stores: Storage Layouts, Compression and Vectorized Execution](l09_concept_row_column_stores.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 writes the two layouts and counts their pages, Step 2 reads and adds one whole row, Step 3 compresses the columns, Step 4 counts runs in three orders of the rows, Step 5 measures a row at a time against a column at once, and the two exercises of *Your Turn* weigh a dashboard's questions and an order of the rows. Before each cell that computes a count, write in a text cell what you expect it to print. Then run it.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u02_analytical/l09_lab_row_column_stores.ipynb)

## Setup

The earthquakes are Lesson 1's saved copy of the USGS catalog: read from the course's folder when the notebook runs
there, and from the course's site on Colab. Each one becomes a row of `quakes`, its time moved to Puerto Rico's clock
and its day taken from that time.

```python
import json
import math
import timeit
import zlib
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
print(len(quakes), "rows:", ", ".join(quakes.columns))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
7088 rows: id, time, day, mag, mag_type, depth_km, net, place
~~~
</details>

This lab is Python only: it writes the table to files and measures them, their bytes, their pages and the time a
loop takes. The files go in `/tmp`, which goes with the session: after a restart of the runtime, run the lab again from
the top.
<!-- #endregion -->

## Step 1: Two layouts on disk

The next cell writes `quakes` twice. **The row file**, `rows.csv`, holds one line a row, every value of the row on it.
**The column files**, in the folder `columns/`, hold one file a column (`mag.txt` holds the magnitudes, one a line).
They are a model of the two layouts, a row store and a column store, not the way PostgreSQL or DuckDB write their
files. In this model, `pages(path)` counts a file's pages: its bytes over 8,192, rounded up. A line may cross a page's
end here, where a database's row store keeps whole rows in a page.

```python
FOLDER = Path("/tmp/layouts")
(FOLDER / "columns").mkdir(parents=True, exist_ok=True)
ROWS = FOLDER / "rows.csv"
quakes.to_csv(ROWS, index=False)                    # row layout: a line a row
COLUMNS = {}
for name in quakes.columns:                         # column layout: a file a column
    COLUMNS[name] = FOLDER / "columns" / f"{name}.txt"
    quakes[name].to_csv(COLUMNS[name], index=False, header=False)

PAGE = 8192                                         # bytes in a page, as PostgreSQL's

def pages(path):
    """The pages a file fills: its bytes over PAGE, rounded up."""
    return math.ceil(path.stat().st_size / PAGE)

print(f"{'rows.csv':13} {ROWS.stat().st_size:8,} bytes {pages(ROWS):3} pages")
for name, path in COLUMNS.items():
    print(f"{name + '.txt':13} {path.stat().st_size:8,} bytes {pages(path):3} pages")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
rows.csv       677,358 bytes  83 pages
id.txt          90,876 bytes  12 pages
time.txt       141,760 bytes  18 pages
day.txt         77,968 bytes  10 pages
mag.txt         33,924 bytes   5 pages
mag_type.txt    21,288 bytes   3 pages
depth_km.txt    32,768 bytes   4 pages
net.txt         21,264 bytes   3 pages
place.txt      257,466 bytes  32 pages
~~~
</details>

The same 7,088 rows fill 83 pages as one row file. As column files, `place` fills 32 pages and `net` only 3.
<!-- #endregion -->

The average magnitude reads one column, `mag`, for every row. In the row file, every page holds some magnitudes, so
all 83 are read; in the column files, only `mag.txt`.

```python
print("average magnitude:", round(quakes["mag"].sum() / len(quakes), 2))
print("pages read: rows.csv", pages(ROWS), "  the column files", pages(COLUMNS["mag"]))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
average magnitude: 2.92
pages read: rows.csv 83   the column files 5
~~~
</details>

The cell computed 2.92 from `quakes`, in memory. From the files, the answer needs all 83 pages of the row file, or the 5 of
`mag.txt`.
<!-- #endregion -->

### Your part: two questions, and the pages in all

**(a)** The busiest day, the day with the most earthquakes: which columns does it read, and how many pages in each
layout? **(b)** The same for the average magnitude by net. Predict both in a text cell, then uncomment the cell and
fill the blanks.

```python
# print("the busiest day:", pages(ROWS), "against", ____)
# print("the average magnitude by net:", pages(ROWS), "against", ____ + ____)
```

**(c)** Add up the bytes and the pages of the eight column files. Why do they fill more pages in all than `rows.csv`?

```python
# together = sum(path.stat().st_size for name, path in COLUMNS.items())
# in_pages = sum(____ for name, path in COLUMNS.items())
# print(f"the column files: {together:,} bytes in {in_pages} pages")
# print(f"rows.csv: {ROWS.stat().st_size:,} bytes in {pages(ROWS)} pages")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
print("the busiest day:", pages(ROWS), "against", pages(COLUMNS["day"]))
print("the average magnitude by net:", pages(ROWS), "against",
      pages(COLUMNS["mag"]) + pages(COLUMNS["net"]))
together = sum(path.stat().st_size for name, path in COLUMNS.items())
in_pages = sum(pages(path) for name, path in COLUMNS.items())
print(f"the column files: {together:,} bytes in {in_pages} pages")
print(f"rows.csv: {ROWS.stat().st_size:,} bytes in {pages(ROWS)} pages")
~~~

~~~text
the busiest day: 83 against 10
the average magnitude by net: 83 against 8
the column files: 677,314 bytes in 87 pages
rows.csv: 677,358 bytes in 83 pages
~~~
</details>

**(a)** The busiest day reads `day` only: 83 pages of `rows.csv` against the 10 of `day.txt`. **(b)** The average by net
reads `mag` and `net`: 83 pages against 5 + 3 = 8. **(c)** The column files hold nearly the same bytes as `rows.csv`, 677,314
against 677,358, but each of the eight files rounds up its own last page, so they fill 87 pages against 83.
<!-- #endregion -->

## Step 2: One whole row

The main shock of January 7, 2020 is the earthquake `pr2020007007`. The next cell finds its row in `quakes`, then
prints the pages that hold its line in `rows.csv` and its value in each column file. `pages_of_line` takes a file and
a line number `k`, and adds up the bytes of the lines before line `k` to find where it starts and ends. `start // PAGE`,
whole division (rounded down), is the page that holds the byte at position `start`, counted from 0.

```python
def pages_of_line(path, k):
    """The pages that hold line k of a file (0 is the first line, and the first page)."""
    lines = path.read_bytes().split(b"\n")
    start = sum(len(line) + 1 for line in lines[:k])
    end = start + len(lines[k])
    return list(range(start // PAGE, end // PAGE + 1))

k = int(quakes.index[quakes["id"] == "pr2020007007"][0])
print("the main shock is row", k)
print("rows.csv:", pages_of_line(ROWS, k + 1))      # line 0 holds the names
for name, path in COLUMNS.items():
    print(f"{name}.txt:", pages_of_line(path, k))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
the main shock is row 6590
rows.csv: [76]
id.txt: [10]
time.txt: [16]
day.txt: [8]
mag.txt: [3]
mag_type.txt: [2]
depth_km.txt: [3]
net.txt: [2]
place.txt: [29]
~~~
</details>

Rows, lines and pages are numbered from 0 here, as Python counts: row 6590 is the 6,591st row, and page 76 of
`rows.csv` is its 77th page. The cell found the row by reading the whole `id` column; a database finds it through an
index. Once found, its whole row is on 1 page of the row file, and on 8 pages of the column files, one in each.
<!-- #endregion -->

### Your part: a new earthquake, and lines across a page's end

**(a)** A new earthquake is added at the end of the table. Which page does each file write? The new line goes where
the file ends: in `rows.csv` it is line `len(quakes) + 1` (line 0 holds the names), in a column file line
`len(quakes)`. A page's free bytes are `PAGE * pages(path) - path.stat().st_size`, and a row of `rows.csv` takes at most
112 bytes. Predict, then uncomment the cell and fill the blanks.

```python
# free = PAGE * pages(ROWS) - ROWS.stat().st_size
# page = pages_of_line(ROWS, len(quakes) + 1)[0]
# print(f"{'rows.csv':13} new line on page {page:2}, {free:5,} bytes free")
# for name, path in COLUMNS.items():
#     free = ____
#     page = pages_of_line(path, ____)[0]
#     print(f"{name + '.txt':13} new line on page {page:2}, {free:5,} bytes free")
```

**(b)** A database's row store keeps whole rows in a page; the row file does not, and some of its lines cross a page's
end. Count them: complete the condition in the loop, then uncomment the cell.

```python
# lines = ROWS.read_bytes().split(b"\n")
# start = 0
# crossing = 0
# for line in lines:
#     end = start + len(line)
#     if ____ != ____:
#         crossing += 1
#     start = end + 1
# print(crossing, "of the", len(quakes), "rows cross a page's end")
```

**(c)** Reading one whole row, adding one row: which of Lesson 1's jobs is this?

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
free = PAGE * pages(ROWS) - ROWS.stat().st_size
page = pages_of_line(ROWS, len(quakes) + 1)[0]
print(f"{'rows.csv':13} new line on page {page:2}, {free:5,} bytes free")
for name, path in COLUMNS.items():
    free = PAGE * pages(path) - path.stat().st_size
    page = pages_of_line(path, len(quakes))[0]
    print(f"{name + '.txt':13} new line on page {page:2}, {free:5,} bytes free")
~~~

~~~text
rows.csv      new line on page 82, 2,578 bytes free
id.txt        new line on page 11, 7,428 bytes free
time.txt      new line on page 17, 5,696 bytes free
day.txt       new line on page  9, 3,952 bytes free
mag.txt       new line on page  4, 7,036 bytes free
mag_type.txt  new line on page  2, 3,288 bytes free
depth_km.txt  new line on page  4,     0 bytes free
net.txt       new line on page  2, 3,312 bytes free
place.txt     new line on page 31, 4,678 bytes free
~~~

~~~python
lines = ROWS.read_bytes().split(b"\n")
start = 0
crossing = 0
for line in lines:
    end = start + len(line)
    if start // PAGE != end // PAGE:
        crossing += 1
    start = end + 1
print(crossing, "of the", len(quakes), "rows cross a page's end")
~~~

~~~text
80 of the 7088 rows cross a page's end
~~~
</details>

**(a)** One page in each file. The row file writes its last page, page 82, which has 2,578 bytes free, room for a row
of 112. Each column file writes its last page too, except `depth_km.txt`: its 32,768 bytes fill 4 pages exactly, so its
new value starts a new page, page 4. One new row is 1 page written in the row layout and 8 in the column layout.
**(b)** 80 of the 7,088 rows: a line starts on one page and ends on the next. **(c)** Lesson 1's transactional work:
recording and correcting each earthquake, a row added and a row read.
<!-- #endregion -->

## Step 3: Compressing columns

Compression tries to store the same values in fewer bytes. The next cell compresses each file with zlib, the method zip
files use, and prints how many times smaller each one gets. Its last lines count, for `day` and `mag`, how many rows
hold the same value as the row before.

```python
def packed(path):
    """Bytes of a file once compressed by zlib, the method zip files use."""
    return len(zlib.compress(path.read_bytes()))

print(f"{'rows.csv':13} {packed(ROWS):7,} bytes compressed")
together = 0
for name, path in COLUMNS.items():
    together += packed(path)
    times = path.stat().st_size / packed(path)
    print(f"{name + '.txt':13} {packed(path):7,} bytes, {times:4.1f} times smaller")
print(f"{'the columns':13} {together:7,} bytes compressed")
for name in ("day", "mag"):                         # a value next to an equal one
    same = (quakes[name] == quakes[name].shift()).sum()
    print(f"{name}: {quakes[name].nunique()} distinct, {same:,} rows equal the one before")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
rows.csv      111,968 bytes compressed
id.txt         17,468 bytes,  5.2 times smaller
time.txt       32,351 bytes,  4.4 times smaller
day.txt           991 bytes, 78.7 times smaller
mag.txt         9,301 bytes,  3.6 times smaller
mag_type.txt      947 bytes, 22.5 times smaller
depth_km.txt    6,109 bytes,  5.4 times smaller
net.txt           664 bytes, 32.0 times smaller
place.txt      20,121 bytes, 12.8 times smaller
the columns    87,952 bytes compressed
day: 370 distinct, 6,718 rows equal the one before
mag: 184 distinct, 131 rows equal the one before
~~~
</details>

Compressed one by one, the column files take 87,952 bytes, against 111,968 for `rows.csv`. They do not shrink alike:
`day.txt` gets 78.7 times smaller, and 6,718 of its 7,088 rows repeat the day of the row before; `mag.txt` only 3.6
times, and 131 of its rows repeat the one before. A column file holds one kind of value, and in `day.txt` most rows
repeat the value of the row before.
<!-- #endregion -->

Dictionary encoding stores each distinct value of a column once, in a dictionary, and each row's code: its value's
position in the dictionary. `dictionary(values)` builds both; `size(values)` counts the bytes of the values written
as text, one after another; `dictionary_size(values)` counts the dictionary's bytes plus a code a row, 1 byte while the
dictionary holds at most 256 values, else 2. The cell tries it on `net`.

```python
def dictionary(values):
    """Each value once, in order of first appearance, and each row's code."""
    distinct = list(dict.fromkeys(values))
    code_of = {v: k for k, v in enumerate(distinct)}
    return distinct, [code_of[v] for v in values]

def size(values):
    """Bytes of the values written one after another, as text."""
    return sum(len(str(v).encode()) for v in values)

def dictionary_size(values):
    """The dictionary's bytes plus a code a row: 1 byte up to 256 values, else 2."""
    distinct, codes = dictionary(values)
    per_code = 1 if len(distinct) <= 256 else 2
    return size(distinct) + per_code * len(codes)

net = list(quakes["net"])
distinct, codes = dictionary(net)
print("dictionary:", distinct, "  codes of rows 78 to 83:", codes[78:84])
print(f"net: {size(net):,} bytes as it is, {dictionary_size(net):,} with a dictionary")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
dictionary: ['pr', 'us']   codes of rows 78 to 83: [0, 0, 1, 0, 0, 0]
net: 14,176 bytes as it is, 7,092 with a dictionary
~~~
</details>

`net` holds two values, so its dictionary is `['pr', 'us']` and each row keeps a code of 1 byte, 0 or 1, in place of
2 letters: 4 bytes of dictionary plus 7,088 codes make 7,092 bytes, against 14,176.
<!-- #endregion -->

A database compresses its columns itself. The next cell gives `quakes` to DuckDB, a database kept in a file (Lesson 10
is about DuckDB itself): `CHECKPOINT` writes the table to the file now, and `pragma_storage_info` lists what DuckDB
stored and the method it chose for each column. The cell shows six columns: the methods DuckDB picks for `id` and
`place` can change from one run to the next, so it leaves them out.

```python
db = duckdb.connect("/tmp/layouts/quakes.duckdb")   # a database in a file
db.sql("DROP TABLE IF EXISTS quakes")
db.from_df(quakes).create("quakes")
db.sql("CHECKPOINT")                                # write it to the file now
chosen = db.sql("""
    SELECT column_name, compression FROM pragma_storage_info('quakes')
    WHERE segment_type <> 'VALIDITY'
      AND column_name NOT IN ('id', 'place')
    ORDER BY column_id""").fetchall()
for name, method in chosen:
    print(f"{name:9} {method}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
time      BitPacking
day       BitPacking
mag       ALP
mag_type  Dictionary
depth_km  ALP
net       Dictionary
~~~
</details>

DuckDB stores `mag_type` and `net` with a dictionary. It uses other methods for the other four columns.
<!-- #endregion -->

### Your part: which columns a dictionary shrinks

**(a)** Of `id`, `time`, `day`, `mag_type` and `place`, which do you expect a dictionary to shrink? Write your guess,
then compute, for each one and for `net`, its distinct values, `size` and `dictionary_size`. Uncomment the cell and fill
the blank. **(b)** Which ones grow, and why? **(c)** Compare with the methods DuckDB chose.

```python
# for name in ("id", "time", "day", "mag_type", "net", "place"):
#     values = list(quakes[name])
#     distinct, codes = dictionary(values)
#     print(f"{name:9} {len(distinct):5,} distinct {size(values):8,} bytes as it is, "
#           f"{____:8,} with a dictionary")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
for name in ("id", "time", "day", "mag_type", "net", "place"):
    values = list(quakes[name])
    distinct, codes = dictionary(values)
    print(f"{name:9} {len(distinct):5,} distinct {size(values):8,} bytes as it is, "
          f"{dictionary_size(values):8,} with a dictionary")
~~~

~~~text
id        7,088 distinct   83,788 bytes as it is,   97,964 with a dictionary
time      7,086 distinct  134,672 bytes as it is,  148,810 with a dictionary
day         370 distinct   70,880 bytes as it is,   17,876 with a dictionary
mag_type      7 distinct   14,200 bytes as it is,    7,105 with a dictionary
net           2 distinct   14,176 bytes as it is,    7,092 with a dictionary
place     1,239 distinct  236,612 bytes as it is,   57,602 with a dictionary
~~~
</details>

**(a)** A dictionary shrinks `day`, `mag_type`, `net` and `place`. **(b)** `id` and `time` grow: almost every value
is distinct, 7,088 and 7,086 of the 7,088 rows, so the dictionary is the column itself, plus a code of 2 bytes a row.
**(c)** DuckDB uses a dictionary for `mag_type` and `net`, where (a) found few distinct values, 7 and 2. It stores `day` and
`time` by bit packing: DuckDB keeps dates and times as numbers, not as text.

The ideas behind this step are in [section 2 of the concept page](l09_concept_row_column_stores.qmd);
[Exercise 4 of the exercise page](l09_exercises_row_column_stores.qmd) builds dictionaries by hand for the university.
<!-- #endregion -->

## Step 4: Runs and the order of the rows

Run-length encoding stores a column as runs: each a value and the number of rows in a row that hold it. How many runs
a column has depends on the order of the rows. `runs(values)` cuts a column into its runs; the cell counts those of
`net` in the saved copy's order, and prints the time of the first and the last row.

```python
def runs(values):
    """A column as runs: each value with how many rows in a row hold it."""
    out = []
    for v in values:
        if out and out[-1][0] == v:
            out[-1][1] += 1
        else:
            out.append([v, 1])
    return out

net_runs = runs(list(quakes["net"]))
print(len(net_runs), "runs of net in the saved copy's order")
print("the first three:", net_runs[:3])
print("first row:", quakes["time"].iloc[0], "  last row:", quakes["time"].iloc[-1])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
881 runs of net in the saved copy's order
the first three: [['pr', 80], ['us', 1], ['pr', 4]]
first row: 2020-12-31 21:15:42   last row: 2019-12-28 00:35:39
~~~
</details>

In the saved copy's order, `net` is cut into 881 runs: 80 rows of `pr`, then 1 of `us`, then 4 of `pr`, and so on.
The first row is the newest earthquake and the last row the oldest.
<!-- #endregion -->

### Your part: three orders of the rows

Count the runs of `day`, `net` and `mag_type` in three orders: the saved copy's; by `net`, then `time`
(`quakes.sort_values(["net", "time"])`); by magnitude, then `time`. Uncomment the cell and fill the blank.
**(a)** Which order gives `net` its fewest runs, and how many? **(b)** Why does `day` have exactly as many runs as days
in the saved copy's order? **(c)** What did sorting by `net` cost `day`?

```python
# orders = {"the saved copy's": quakes,
#           "by net": quakes.sort_values(["net", "time"]),
#           "by magnitude": quakes.sort_values(____)}
# for order, frame in orders.items():
#     counts = [len(runs(list(frame[name]))) for name in ("day", "net", "mag_type")]
#     print(f"{order:17} day {counts[0]:5}  net {counts[1]:4}  mag_type {counts[2]:5}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
orders = {"the saved copy's": quakes,
          "by net": quakes.sort_values(["net", "time"]),
          "by magnitude": quakes.sort_values(["mag", "time"])}
for order, frame in orders.items():
    counts = [len(runs(list(frame[name]))) for name in ("day", "net", "mag_type")]
    print(f"{order:17} day {counts[0]:5}  net {counts[1]:4}  mag_type {counts[2]:5}")
~~~

~~~text
the saved copy's  day   370  net  881  mag_type  1264
by net            day   474  net    2  mag_type   746
by magnitude      day  5652  net  485  mag_type   775
~~~
</details>

**(a)** By `net`, then `time`: 2 runs of `net`, all the `pr` rows and then all the `us` rows. **(b)** The saved copy
is in order of time, newest first, as the cell's first and last row show, so each day's rows are together, and a day
is one run: 370 runs for 370 days, from December 28, 2019 on. **(c)** More runs of `day`, 474 against 370: within each net the
rows stay in order of time, so a day with earthquakes of both nets comes twice, once in each net's rows.
<!-- #endregion -->

## Step 5: A row at a time, or a column at once

A database runs a query as a few steps, and each step can take one row at a time or a vector of a column's values at
a time. The next cell adds up the 7,088 magnitudes two ways. `row_at_a_time()` is a Python loop that takes one row,
then the next, and adds its `mag`. `column_at_once()` asks pandas for the sum of the whole column in one call.
`timeit.repeat` runs each function several times a round (the loop 5 times, the column sum 50) in 5 rounds; the
cell keeps the best round and divides by its runs, the time of one call. It prints no time, only the totals and a
verdict: the totals are the control, the evidence that both ways did the same work.

```python
def row_at_a_time():
    total = 0.0
    for row in quakes.itertuples():                 # one row, then the next
        total += row.mag
    return total

def column_at_once():
    return quakes["mag"].sum()                      # the whole column in one call

slow = min(timeit.repeat(row_at_a_time, number=5, repeat=5)) / 5
fast = min(timeit.repeat(column_at_once, number=50, repeat=5)) / 50
print("the totals, unrounded:", row_at_a_time(), float(column_at_once()))
print("the same total, rounded:", round(row_at_a_time(), 2) == round(column_at_once(), 2))
print("a row at a time more than 10 times slower:", slow > 10 * fast)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
the totals, unrounded: 20668.630000000063 20668.629999999997
the same total, rounded: True
a row at a time more than 10 times slower: True
~~~
</details>

The two totals differ in their last digits, 20668.630000000063 and 20668.629999999997: the two ways add the same
magnitudes in another order, and a computer's sum of decimals depends on that order. So the control compares them
rounded to 2 decimals, and they agree: 20668.63. With the same data and the same total, a row at a time was more than
10 times slower on this machine.
<!-- #endregion -->

### Your part: the ratio, the vectors, and what was measured

**(a)** Print your machine's ratio, `slow / fast`. Run the cell above again, then this one: is the ratio the same?

```python
# print(____ / ____)
```

**(b)** DuckDB takes vectors of 2,048 values. How many vectors for 2,000,000 rows? Use `math.ceil`.

```python
# print("2,000,000 rows:", math.ceil(____ / ____), "vectors of 2,048 values")
```

**(c)** What does the measurement show, what is its control, and what does it not show?

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
print(slow / fast)
~~~

~~~python
print("2,000,000 rows:", math.ceil(2000000 / 2048), "vectors of 2,048 values")
~~~

~~~text
2,000,000 rows: 977 vectors of 2,048 values
~~~
</details>

**(a)** The ratio is far above 10 here, and it changes at each run and on each machine: it is a measurement, not a
constant. **(b)** For 2,000,000 rows, 977 vectors: a step called once a vector is called 977 times, against
2,000,000 times a row at a time. **(c)** It shows that the loop pays Python's work for each row: here, one call for the whole column took far less time
than 7,088 trips around the loop. Its control is the same data and the same total. It does not show anything about
pages, PostgreSQL or DuckDB: both ways read the same table, already in memory.
<!-- #endregion -->

## Your Turn

### Exercise 1: A dashboard's questions

A dashboard asks five questions each morning. Each one reads these columns of every row, or one whole row:

| Question | Columns read |
|---|---|
| earthquakes a day | `day` |
| the largest of each month | `time`, `mag` |
| the average depth by net | `depth_km`, `net` |
| everything about `pr2020007007` | one whole row |
| the ten places with most earthquakes | `place` |

**(a)** Predict, then compute with `pages(...)` and the output of Step 2's cell, the pages each layout reads for each
question. **(b)** How many pages for the five together, in each layout? **(c)** Which layout for this dashboard, and
which question costs it more?

```python
# TODO: (a) for each question, the pages of
# rows.csv and of the column files; (b) the totals
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
QUESTIONS = [("earthquakes a day", ["day"]),
             ("the largest of each month", ["time", "mag"]),
             ("the average depth by net", ["depth_km", "net"]),
             ("everything about pr2020007007", "row"),
             ("the ten places with most earthquakes", ["place"])]
rows_total, columns_total = 0, 0
for question, names in QUESTIONS:
    if names == "row":                              # one whole row: Step 2
        in_rows = len(pages_of_line(ROWS, k + 1))
        in_columns = sum(len(pages_of_line(path, k)) for name, path in COLUMNS.items())
    else:
        in_rows = pages(ROWS)
        in_columns = sum(pages(COLUMNS[name]) for name in names)
    rows_total += in_rows
    columns_total += in_columns
    print(f"{question:37} rows.csv {in_rows:3}  columns {in_columns:3}")
print(f"{'together':37} rows.csv {rows_total:3}  columns {columns_total:3}")
~~~

~~~text
earthquakes a day                     rows.csv  83  columns  10
the largest of each month             rows.csv  83  columns  23
the average depth by net              rows.csv  83  columns   7
everything about pr2020007007         rows.csv   1  columns   8
the ten places with most earthquakes  rows.csv  83  columns  32
together                              rows.csv 333  columns  80
~~~
</details>

**(a)** Each question that reads some columns of every row reads all 83 pages of `rows.csv`, and only its columns'
pages in the column files: 10, 18 + 5 = 23, 4 + 3 = 7 and 32. The whole row of `pr2020007007` is 1 page against 8.
**(b)** 333 pages against 80. **(c)** The column store: four of the five questions read one or two columns of every row.
Everything about one earthquake costs it 8 pages against 1, and the ten places read its largest column file, the 32
pages of `place.txt`.
<!-- #endregion -->

### Exercise 2: Which order to keep

A column store will keep `quakes` in one order of the rows, and the questions it gets group by `day` and by `net`.

**(a)** For three orders, the saved copy's, by `net` then `time`, and by `mag_type` then `time`, count the runs of
`day`, `net` and `mag_type` (Step 4 counted the first two orders: reuse them), and the bytes of the columns compressed
by zlib, all together. For an order `frame`, the compressed bytes are

~~~python
sum(len(zlib.compress(frame[n].to_csv(index=False, header=False).encode()))
    for n in frame.columns)
~~~

**(b)** Which order, and what does it cost? **(c)** Did zlib's bytes follow the runs?

```python
# TODO: (a) for each order, the runs of day,
# net and mag_type, and zlib's bytes of its columns
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
orders = {"the saved copy's": quakes,
          "by net, then time": quakes.sort_values(["net", "time"]),
          "by mag_type, then time": quakes.sort_values(["mag_type", "time"])}
for order, frame in orders.items():
    counts = [len(runs(list(frame[name]))) for name in ("day", "net", "mag_type")]
    in_bytes = sum(len(zlib.compress(frame[n].to_csv(index=False, header=False).encode()))
                   for n in frame.columns)
    print(f"{order:23} day {counts[0]:4}  net {counts[1]:4}  mag_type {counts[2]:4}  "
          f"zlib {in_bytes:6,} bytes")
~~~

~~~text
the saved copy's        day  370  net  881  mag_type 1264  zlib 87,952 bytes
by net, then time       day  474  net    2  mag_type  746  zlib 87,622 bytes
by mag_type, then time  day  546  net  477  mag_type    7  zlib 88,234 bytes
~~~
</details>

**(a)** The table above. **(b)** By `net`, then `time`: `net` has its fewest runs, 2, and `day` a few more than in
the saved copy's order, 474 against 370. **(c)** Hardly. By `net`, then `time` is the smallest, but the three totals are within 1% of each other,
while the runs of `net` go from 881 to 2. zlib finds repeats nearby, not only next to each other. Runs matter to
run-length encoding: measure the encoding you will use.
<!-- #endregion -->

## Summary

- A row store keeps each row's values together; a column store keeps each column's values together. Here the row file
  fills 83 pages and the eight column files 87.
- A question that reads some columns of every row reads every page of the row file, and only those columns' pages in
  the column files: 83 pages against 5 for the average magnitude. One whole row is the other way round: 1 page against 8,
  read or written.
- Compression tries to store the same values in fewer bytes; what it saves depends on the column. A dictionary shrinks a column
  with few distinct values (`net`: 14,176 bytes to 7,092) and grows one whose values are almost all distinct (`id`,
  `time`). DuckDB chose a dictionary for `mag_type` and `net`.
- Runs depend on the order of the rows: `net` has 881 in the saved copy's order and 2 by `net`, then `time`, which
  gives `day` 474 runs in place of 370.
- A row at a time against a column at once is measured beside its control, the same data and the same total. The
  measurement says nothing about pages or a database. Lesson 10 takes up DuckDB itself.

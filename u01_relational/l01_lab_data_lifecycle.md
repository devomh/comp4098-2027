---
title: "Lab: The Data Lifecycle: From an Earthquake Catalog to an Answer"
unit: "I"
lesson: 1
type: lab
tags: [data lifecycle, web API, JSON, SQL, transaction, parquet, earthquakes, Puerto Rico, duckdb, pandas]
difficulty: introductory
duration: "80 mins"
---

# Lab: The Data Lifecycle: From an Earthquake Catalog to an Answer

**Goal:** take one set of data through the five stages, capture, store, process, analyze and archive. You ask a web
service for earthquakes around Puerto Rico, turn its nested answer into a table, answer questions with SQL, break a
load on purpose to see what it leaves behind, and save the table with a note that explains it. This lab goes with
the concept page [The Data Lifecycle: From an Earthquake Catalog to an Answer](l01_concept_data_lifecycle.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The lab starts in class, with Steps 1 to 4; Steps 5 and 6 and the three exercises of *Your Turn* are for later.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u01_relational/l01_lab_data_lifecycle.ipynb)

## Setup

A Colab notebook runs on a computer that Google lends you for a while: that is a **session**. Each cell uses what the
cells above it made, so the order matters. If the session ends, everything in its memory is gone: start again from the
top. Your copy in Drive keeps the text and the code.

The first cell installs `jupysql`, which lets a cell hold SQL. Run it once in each session.

```python
%pip install -q jupysql==0.11.1
```

The second cell brings the tools and opens a database. DuckDB is a database that runs inside Python, with no server to
start. The first line, `%%capture`, keeps the notes of the packages out of sight, so this cell prints nothing; an error
would still show.

```python
%%capture
import json
from pathlib import Path

import duckdb
import pandas as pd
import requests

con = duckdb.connect()          # a database in memory: it ends with the session
%load_ext sql
%config SqlMagic.feedback = 0
%config SqlMagic.displaycon = False
%sql con --alias lab
```

From here on, a cell that starts with `%%sql` holds SQL only. It runs on the database `con` and shows its result as a
table of at most 10 rows. `%%sql` must be the first line of its cell: not even a comment goes above it.

The third cell reads **the saved copy**: the answer that the service gave on 2026-12-14 to one request, for all the
earthquakes of magnitude 2.5 or more around Puerto Rico from 2019-12-28 to 2020-12-31. It has every event of that
request, in the service's shape and order, with the fields we use. "Around Puerto Rico" means inside a box on the map,
so some of them are near the Dominican Republic or the Virgin Islands.

```python
COPY = Path("data/quakes_2020.geojson")
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/quakes_2020.geojson"
if COPY.exists():
    saved = json.loads(COPY.read_text(encoding="utf-8"))
else:
    saved = requests.get(URL, timeout=60).json()
print("events in the saved copy:", len(saved["features"]))
print("events the service announced:", saved["metadata"]["count"])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
events in the saved copy: 7088
events the service announced: 7088
~~~
</details>

The service's answer announces how many events it holds. Here the two numbers agree: nothing shows that the copy
stopped early. You will need this comparison again in Step 5.

**Source and license:** U.S. Geological Survey (USGS), ANSS Comprehensive Earthquake Catalog. The USGS's own data is in
the public domain in the United States. Credit also goes to the Puerto Rico Seismic Network, which contributed most of
these records (6,450 of them).
<!-- #endregion -->

## Step 1: Capture: ask the service

The first stage is **capture**: to get the data from its source. The USGS answers questions about earthquakes at a web
address. The question is the address itself: after the `?` come the conditions, joined by `&`.

We write the conditions as a Python dictionary, and `requests` builds the address. `AROUND_PR` has what every request of
this lab shares, and `{**AROUND_PR, ...}` is a copy of it with more conditions. This one asks for a single day,
2020-01-07. The service reads its dates in UTC, so it is a **UTC day**.

```python
SERVICE = "https://earthquake.usgs.gov/fdsnws/event/1/query"
AROUND_PR = {"format": "geojson", "minmagnitude": 2.5,
             "minlatitude": 17, "maxlatitude": 19.5,
             "minlongitude": -68.5, "maxlongitude": -64.5}

def address(params):
    """The request as one web address, a condition a line."""
    url = requests.Request("GET", SERVICE, params=params).prepare().url
    return url.replace("&", "\n    &")

one_day = {**AROUND_PR, "starttime": "2020-01-07", "endtime": "2020-01-08"}
print(address(one_day))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson
    &minmagnitude=2.5
    &minlatitude=17
    &maxlatitude=19.5
    &minlongitude=-68.5
    &maxlongitude=-64.5
    &starttime=2020-01-07
    &endtime=2020-01-08
~~~
</details>

Nothing was sent yet. This is only the address, printed with one condition on each line so you can read it. Section 2 of
the concept page reads it part by part.
<!-- #endregion -->

Now we send it. A service on the network can be slow, can be down, or can refuse the request, and a program must expect
that. `timeout=20` gives up after 20 seconds of silence, `raise_for_status()` turns a refusal into a Python error, and
the `except` turns any of these problems into `None`, "no answer". Then we compare the events that arrived with the
number that the answer announces.

```python
def ask(params):
    """The service's answer as Python objects, or None if there is none."""
    try:
        reply = requests.get(SERVICE, params=params, timeout=20)
        reply.raise_for_status()
        return reply.json()
    except requests.RequestException:
        return None

answer = ask(one_day)
if answer is None:
    print("no answer: go on with the saved copy")
else:
    print("as many as announced:", len(answer["features"]) == answer["metadata"]["count"])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
as many as announced: True
~~~
</details>

Nothing shows that the answer was cut on its way. If you see the other message, the service did not answer you. Go on:
no later step needs its answer.
<!-- #endregion -->

How many events are there?

```python
len(answer["features"]) if answer else "no answer"
```

<!-- #region -->
On 2026-12-14 the service answered 207 events for this day, as many as the saved copy has. Your number may be different.
The catalog is corrected, sometimes years later: the record of the magnitude 6.4 earthquake was last changed on
2025-12-22. That is why we give the date of the request with its number, and why the lab uses the saved copy from here
on.
<!-- #endregion -->

### Your part: a higher minimum

Ask for the same day, but only for earthquakes of magnitude 4.5 or more. Complete the blank and run the cell. To
uncomment several lines in Colab, select them and press Ctrl+/ (Cmd+/ on a Mac).

```python
# strong = {**one_day, "minmagnitude": ____}
# print(address(strong))
# strong_answer = ask(strong)
# len(strong_answer["features"]) if strong_answer else "no answer"
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
strong = {**one_day, "minmagnitude": 4.5}
print(address(strong))
strong_answer = ask(strong)
len(strong_answer["features"]) if strong_answer else "no answer"
~~~

~~~text
https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson
    &minmagnitude=4.5
    &minlatitude=17
    &maxlatitude=19.5
    &minlongitude=-68.5
    &maxlongitude=-64.5
    &starttime=2020-01-07
    &endtime=2020-01-08
~~~

Check the address first: only `minmagnitude` changed. The new value takes the place of the 2.5 that `one_day` had. The
saved copy has 9 events of magnitude 4.5 or more on that UTC day, and on 2026-12-14 the service gave the same count.
Yours may be different.
</details>
<!-- #endregion -->

## Step 2: Process: one event, one row

The saved copy is already stored: it is a file in the course's repository, and the Setup read it. To ask it questions
with SQL we need a table, and the answer of the service is not one: it is JSON, with objects inside objects. Let us look
at one event, the largest in the saved copy. `next(...)` takes the first event whose `id` is the one we want.

```python
main_shock = next(e for e in saved["features"] if e["id"] == "pr2020007007")
print(json.dumps(main_shock, indent=2))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
{
  "type": "Feature",
  "id": "pr2020007007",
  "properties": {
    "mag": 6.4,
    "magType": "mw",
    "place": "4 km SSE of Indios, Puerto Rico",
    "time": 1578385467370,
    "updated": 1766427943578,
    "felt": 1615,
    "sig": 1820,
    "net": "pr"
  },
  "geometry": {
    "type": "Point",
    "coordinates": [
      -66.8113,
      17.9578,
      6
    ]
  }
}
~~~
</details>

To reach a value, follow its path from the outside to the inside. The magnitude is
`main_shock["properties"]["mag"]`. The coordinates are a list: position 0 is the longitude, position 1 the latitude
and position 2 the depth in km, so the depth is `main_shock["geometry"]["coordinates"][2]`. The time is a count of
milliseconds since the start of 1970, in UTC.
<!-- #endregion -->

The next cell does that for every event. Read it in three parts:

1. The loop makes **one row for each earthquake**, with one path for each column.
2. `time_utc` becomes a time that we can read, cut to the whole second. `time` is the same moment on **Puerto Rico's
   clock**, UTC minus 4 hours, all year.
3. Each clock gives its own day: `day_utc` is the UTC day, and `day` and `month` are Puerto Rico's.

The last lines give the table a name in the database, `quakes`, so SQL can use it.

```python
rows = []
for event in saved["features"]:
    p = event["properties"]
    rows.append({"id": event["id"], "time_utc": p["time"], "mag": p["mag"],
                 "depth_km": event["geometry"]["coordinates"][2], "place": p["place"]})
quakes = pd.DataFrame(rows)

quakes["time_utc"] = pd.to_datetime(quakes["time_utc"], unit="ms").dt.floor("s")
quakes["time"] = quakes["time_utc"] - pd.Timedelta(hours=4)     # Puerto Rico's clock
quakes["day_utc"] = quakes["time_utc"].dt.date
quakes["day"] = quakes["time"].dt.date
quakes["month"] = quakes["time"].dt.strftime("%Y-%m")

con.register("quakes", quakes)                                  # now SQL knows the name
print(len(quakes), "rows, one per earthquake")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
7088 rows, one per earthquake
~~~
</details>

There are as many rows as events in the saved copy. "One row per earthquake" is a decision, and it fits our questions:
to count rows is to count earthquakes.
<!-- #endregion -->

Now the first query. It shows the two clocks side by side for the three newest events.

```python
%%sql
SELECT time_utc, time, day_utc, day, mag
FROM quakes
ORDER BY time DESC
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---------------------+---------------------+------------+------------+------+
|       time_utc      |         time        |  day_utc   |    day     | mag  |
+---------------------+---------------------+------------+------------+------+
| 2021-01-01 01:15:42 | 2020-12-31 21:15:42 | 2021-01-01 | 2020-12-31 | 3.01 |
| 2021-01-01 00:14:07 | 2020-12-31 20:14:07 | 2021-01-01 | 2020-12-31 | 3.14 |
| 2020-12-31 21:18:00 | 2020-12-31 17:18:00 | 2020-12-31 | 2020-12-31 | 3.34 |
+---------------------+---------------------+------------+------------+------+
~~~
</details>

The first two change day with the clock, and even year: in UTC they belong to 2021, and in Puerto Rico it was still
the night of December 31. The third one is on the same day by both clocks. Neither clock is wrong, but we have to
choose one and say which.
<!-- #endregion -->

### Your part: two more paths

From the newest event of the saved copy, get its latitude and the number of people who reported that they felt it. Write
the two paths.

```python
newest = saved["features"][0]
# print("latitude:", newest____)
# print("people who reported that they felt it:", newest____)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
newest = saved["features"][0]
print("latitude:", newest["geometry"]["coordinates"][1])
print("people who reported that they felt it:", newest["properties"]["felt"])
~~~

~~~text
latitude: 17.9015
people who reported that they felt it: 3
~~~

The latitude is position 1 of the list. Position 0 is the longitude: if you got a negative number, you took that
one. Nothing in the list says which number is which, so you have to know the order.
</details>
<!-- #endregion -->

## Step 3: Process: whose day is it?

Which day had the most earthquakes of magnitude 3 or more? The query needs a column for the day, and we have two. First,
the UTC day.

```python
%%sql
SELECT day_utc, COUNT(*) AS n
FROM quakes
WHERE mag >= 3
GROUP BY day_utc
ORDER BY n DESC
LIMIT 2
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+----+
|  day_utc   | n  |
+------------+----+
| 2020-01-11 | 72 |
| 2020-01-07 | 70 |
+------------+----+
~~~
</details>

By the UTC day, the answer is January 11.
<!-- #endregion -->

Now the same question, with Puerto Rico's day.

```python
%%sql
SELECT day, COUNT(*) AS n
FROM quakes
WHERE mag >= 3
GROUP BY day
ORDER BY n DESC
LIMIT 2
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+----+
|    day     | n  |
+------------+----+
| 2020-01-07 | 75 |
| 2020-01-11 | 74 |
+------------+----+
~~~
</details>

The answer is now January 7. The earthquakes are the same, and so is the question. What changed is a decision of the
**process** stage, the clock that gives each event its day, and no error message told us. A person who reads only the
final answer cannot see that decision, so the answer must say it: "by Puerto Rico's clock".
<!-- #endregion -->

### Your part: how much changes with the clock?

For the conditions you need two things. A date goes in single quotes, as `'2020-01-07'`, and `<>` means "not equal".

**(a)** How many events change day with the clock? Complete the query.

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM quakes
# WHERE ____
```

**(b)** January 7 has 207 events by UTC and also 207 by Puerto Rico's clock, of any magnitude in the table. Are they the
same events? Count those that are on January 7 by **both** clocks.

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM quakes
# WHERE ____ AND ____
```

**(c)** In words: why can two equal counts hide a change?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** The two columns must be different, `day <> day_utc`:

~~~python
%%sql
SELECT COUNT(*) AS n
FROM quakes
WHERE day <> day_utc
~~~

~~~text
+------+
|  n   |
+------+
| 1199 |
+------+
~~~

They are the events from 8 in the evening to midnight in Puerto Rico. At those hours it is already the next day in UTC.

**(b)** No:

~~~python
%%sql
SELECT COUNT(*) AS n
FROM quakes
WHERE day = '2020-01-07' AND day_utc = '2020-01-07'
~~~

~~~text
+-----+
|  n  |
+-----+
| 184 |
+-----+
~~~

Only 184 events are on January 7 by both clocks.

**(c)** When we go from one clock to the other, 23 events leave January 7 and 23 others enter. The count stays at 207. A
count says how many events there are, and nothing about which ones.
</details>
<!-- #endregion -->

## Step 4: Analyze: from a question to a query

In the **analyze** stage we ask. Before writing a query, say the question in words and find the clause that each word
becomes. First question: **the three largest in the saved copy.**

| In the question | In the query |
|---|---|
| in the saved copy | `FROM quakes` |
| largest | `ORDER BY mag DESC` |
| three | `LIMIT 3` |
| what we want to see of each one | `SELECT time, mag` |

```python
%%sql
SELECT time, mag
FROM quakes
ORDER BY mag DESC
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---------------------+-----+
|         time        | mag |
+---------------------+-----+
| 2020-01-07 04:24:27 | 6.4 |
| 2020-01-11 08:54:45 | 5.9 |
| 2020-01-06 06:32:18 | 5.8 |
+---------------------+-----+
~~~
</details>

The three are from the same week of January. The first one is the event that you printed in Step 2.
<!-- #endregion -->

Second question: **the five months with most earthquakes of magnitude 3 or more, and the largest of each.** The answer is
about months, not about single earthquakes, so the rows must be grouped.

| In the question | In the query |
|---|---|
| of magnitude 3 or more | `WHERE mag >= 3` |
| months, of each | `GROUP BY month` |
| how many | `COUNT(*) AS n` |
| the largest | `MAX(mag) AS largest` |
| with most | `ORDER BY n DESC` |
| five | `LIMIT 5` |

```python
%%sql
SELECT month, COUNT(*) AS n, MAX(mag) AS largest
FROM quakes
WHERE mag >= 3
GROUP BY month
ORDER BY n DESC
LIMIT 5
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---------+-----+---------+
|  month  |  n  | largest |
+---------+-----+---------+
| 2020-01 | 665 |   6.4   |
| 2020-02 | 281 |   5.0   |
| 2020-05 | 204 |   5.4   |
| 2020-03 | 182 |   4.8   |
| 2020-04 | 166 |   4.1   |
+---------+-----+---------+
~~~
</details>

The order is by `n`, not by `largest`: May had fewer earthquakes of magnitude 3 or more than February, but its
largest, 5.4, is above February's, 5.0. "The month with most earthquakes" and "the month with the largest earthquake" are
two questions, and each one needs its own `ORDER BY`.
<!-- #endregion -->

### Your part: two days of January

**The two days of January 2020 with most earthquakes of magnitude 4 or more.** Complete the three clauses. A month is
written as text, `'2020-01'`.

```python
# %%sql
# SELECT day, COUNT(*) AS n
# FROM quakes
# WHERE month = ____ AND ____
# GROUP BY ____
# ORDER BY ____
# LIMIT 2
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT day, COUNT(*) AS n
FROM quakes
WHERE month = '2020-01' AND mag >= 4
GROUP BY day
ORDER BY n DESC
LIMIT 2
~~~

~~~text
+------------+----+
|    day     | n  |
+------------+----+
| 2020-01-07 | 28 |
| 2020-01-11 | 14 |
+------------+----+
~~~

January 7 had twice as many as January 11. In Step 3, with magnitude 3 or more, the same two days were almost equal, 75
and 74. The minimum in the `WHERE` is part of the question, so it must be part of the answer.
</details>
<!-- #endregion -->

## Step 5: Store: a load that stops halfway

We come back to the **store** stage, now that you have queries that can show what a bad load does to the answers. Until
now the service's answer was stored as a file; here, to store means to put the same events in a table of a new database. Such
a load can stop halfway: the network goes down while the rows are arriving. We will make that happen on purpose, always
in the same place, and compare two ways of loading.

Read the next cell; you do not have to learn it. `load` makes a new database with an empty table called `loaded` and
adds the first 6,000 events. Then the connection "fails", and the rest never arrives. The difference is in two lines:

- `begin` opens a **transaction**, a group of changes that the database treats as one;
- `rollback` undoes everything since `begin`.

In Lesson 8 you will write transactions in SQL. `summary` says in one line what a database has in `loaded`.

```python
def load(events, together):
    """A new database with the first 6,000 events: then the connection fails, on purpose."""
    db = duckdb.connect()
    db.from_df(events).limit(0).create("loaded")        # an empty table with the same columns
    if together:
        db.begin()                                      # from here on, all or nothing
    try:
        db.append("loaded", events.head(6000))
        raise ConnectionError("the network went down")  # the rest never arrives
    except ConnectionError:
        if together:
            db.rollback()                               # undo everything since begin
    return db

def summary(db):
    n, first, last, largest = db.sql(
        "SELECT COUNT(*), MIN(day), MAX(day), MAX(mag) FROM loaded").fetchone()
    return f"{n} events" + (f", {first} to {last}, largest {largest}" if n else "")

loose = load(quakes, together=False)
whole = load(quakes, together=True)
print("without a transaction:", summary(loose))
print("with a transaction:   ", summary(whole))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
without a transaction: 6000 events, 2020-01-11 to 2020-12-31, largest 5.4
with a transaction:    0 events
~~~
</details>

With the transaction, the failed load left no rows: the table is empty, and the load can be repeated. Without it, the
table has 6,000 events and looks normal. But the events come newest first, so the ones that did not arrive are the
oldest, and among them is the earthquake of magnitude 6.4. This table says that the largest was 5.4.
<!-- #endregion -->

What does the incomplete table answer to other questions? `loose` is another database, not the one that `%%sql` uses, so
we send the query from Python: `fetchone()` takes the first row of the result, and the `*` prints its values separated by
spaces. First, the day with most events, in the interrupted load and then in `quakes`.

```python
print(*loose.sql("SELECT day, COUNT(*) AS n FROM loaded GROUP BY day ORDER BY n DESC LIMIT 1").fetchone())
print(*con.sql("SELECT day, COUNT(*) AS n FROM quakes GROUP BY day ORDER BY n DESC LIMIT 1").fetchone())
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
2020-01-12 113
2020-01-07 207
~~~
</details>

The interrupted load gives another day, and it gives it with the same confidence. January 7 is not in that table, whose
first day is January 11.
<!-- #endregion -->

Now the month with most events, in the same order.

```python
print(*loose.sql("SELECT month, COUNT(*) AS n FROM loaded GROUP BY month ORDER BY n DESC LIMIT 1").fetchone())
print(*con.sql("SELECT month, COUNT(*) AS n FROM quakes GROUP BY month ORDER BY n DESC LIMIT 1").fetchone())
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
2020-01 1242
2020-01 2215
~~~
</details>

The month is right and its count is wrong. January lost many of its events and still has more than any other month. Some
answers of an incomplete table come out right by luck, so one right answer does not show that the load is fine.

How can you find out? By comparing with something from outside the table. `loose` has 6,000 events and the service
announced 7,088. Each row is one of those events, so the two numbers should be equal, and they are not: something is
wrong. In Exercise 3, at the end of this lab, you write that check.
<!-- #endregion -->

## Step 6: Archive: a file and its note

The database `con` is in memory, so it ends with the session. To **archive** is to keep the data so that someone can use
it later, maybe you in two years. That takes a file and a note that explains it.

For the file we use **Parquet**, a compact format that keeps the type of each column (Lesson 10). We write it, read it
back and compare.

```python
ARCHIVE = "/tmp/quakes_2020.parquet"
con.table("quakes").write_parquet(ARCHIVE)
back = con.read_parquet(ARCHIVE)
print("as many rows as quakes:", len(back) == len(quakes))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
as many rows as quakes: True
~~~
</details>

The file was written and it can be read. But the file does not say what we decided: whose clock gives `day`, or which
minimum magnitude we asked for.
<!-- #endregion -->

The note says it, in five parts: the request and its date, what a row is, whose clock each column uses, the source and
its license, and what else is kept. The date and the address come from the saved copy itself. The first line of the cell
writes the saved copy beside the other files, because in Colab the Setup only read it into memory.

```python
Path("/tmp/quakes_2020.geojson").write_text(json.dumps(saved))
when = pd.to_datetime(saved["metadata"]["generated"], unit="ms").date()
note = f"""quakes_2020.parquet

1. Request, answered on {when}:
{saved["metadata"]["url"]}
2. One row is one earthquake of that answer.
3. Clocks: time, day and month are Puerto Rico's (UTC minus 4 hours);
   time_utc and day_utc are UTC.
4. Source: U.S. Geological Survey (USGS), ANSS Comprehensive Earthquake
   Catalog. The USGS's own data is in the public domain in the United
   States. Credit also to the Puerto Rico Seismic Network.
5. Kept too: the saved copy, quakes_2020.geojson. The fields that it
   does not have are available only from the service."""
Path("/tmp/quakes_2020.txt").write_text(note)
print(note.replace("&", "\n    &"))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
quakes_2020.parquet

1. Request, answered on 2026-12-14:
https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson
    &starttime=2019-12-28T04:00:00
    &endtime=2021-01-01T04:00:00
    &minmagnitude=2.5
    &minlatitude=17
    &maxlatitude=19.5
    &minlongitude=-68.5
    &maxlongitude=-64.5
2. One row is one earthquake of that answer.
3. Clocks: time, day and month are Puerto Rico's (UTC minus 4 hours);
   time_utc and day_utc are UTC.
4. Source: U.S. Geological Survey (USGS), ANSS Comprehensive Earthquake
   Catalog. The USGS's own data is in the public domain in the United
   States. Credit also to the Puerto Rico Seismic Network.
5. Kept too: the saved copy, quakes_2020.geojson. The fields that it
   does not have are available only from the service.
~~~
</details>

The file has the whole address on one line, ready to copy; only the printout breaks it before each `&`. Look at the two
times of the request: 04:00 in UTC is midnight in Puerto Rico, so the period is made of whole days on the island.

We keep the saved copy too because the table is the result of our decisions. If one of them was wrong, we can make the
table again from the copy, without asking the service.

The folder `/tmp` goes away with the session. It has three files to keep: the table, the saved copy and the note. To
download them, open Colab's Files panel, go up one folder (`..`) and open `tmp`. Their names start with `quakes_2020`.
<!-- #endregion -->

## Your Turn

Three exercises, with no steps given. A cell can hold one `%%sql` query: write `%%sql` on its first line, in place of
the `# TODO`.

### Exercise 1: After January

January was not the end. Use `quakes` to look at the months from February on: `month >= '2020-02'`.

**(a)** The three largest earthquakes from February on: their time and their magnitude.

```python
# TODO: your query for (a)
```

**(b)** The three days from February on with most earthquakes, of any magnitude in the table.

```python
# TODO: your query for (b)
```

**(c)** In the whole table: how many earthquakes were at 100 km of depth or more, and how deep was the deepest? Both
in one row. Then, with another query, where was the deepest?

```python
# TODO: your first query for (c)
```

```python
# TODO: your second query for (c)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT time, mag
FROM quakes
WHERE month >= '2020-02'
ORDER BY mag DESC
LIMIT 3
~~~

~~~text
+---------------------+-----+
|         time        | mag |
+---------------------+-----+
| 2020-05-02 07:13:18 | 5.4 |
| 2020-07-03 16:49:45 | 5.3 |
| 2020-02-04 10:45:55 | 5.0 |
+---------------------+-----+
~~~

**(b)** "Of any magnitude in the table" adds no condition on `mag`:

~~~python
%%sql
SELECT day, COUNT(*) AS n
FROM quakes
WHERE month >= '2020-02'
GROUP BY day
ORDER BY n DESC
LIMIT 3
~~~

~~~text
+------------+----+
|    day     | n  |
+------------+----+
| 2020-06-28 | 62 |
| 2020-02-01 | 59 |
| 2020-05-02 | 54 |
+------------+----+
~~~

From February on, the day with most earthquakes, June 28, is not the day of the largest one, May 2.

**(c)** With `COUNT` and `MAX`, and no `GROUP BY`, the rows that pass the `WHERE` give one row together:

~~~python
%%sql
SELECT COUNT(*) AS n, MAX(depth_km) AS deepest
FROM quakes
WHERE depth_km >= 100
~~~

~~~text
+----+---------+
| n  | deepest |
+----+---------+
| 30 |  159.0  |
+----+---------+
~~~

~~~python
%%sql
SELECT place, depth_km
FROM quakes
ORDER BY depth_km DESC
LIMIT 1
~~~

~~~text
+--------------------------------------------+----------+
|                   place                    | depth_km |
+--------------------------------------------+----------+
| 37 km SE of Punta Cana, Dominican Republic |  159.0   |
+--------------------------------------------+----------+
~~~

The deepest one was not in Puerto Rico, but it is inside the box of the request. That is why we say "earthquakes around
Puerto Rico".
</details>
<!-- #endregion -->

### Exercise 2: Another request, another average

A report says: "the average earthquake around Puerto Rico in this period had magnitude 2.9".

**(a)** Find the count, the average (2 decimals) and the maximum of `mag` in three cases:

- all of `quakes`;
- `mag >= 3`;
- `mag >= 4`.

**Hint for (a):** `ROUND(AVG(...), 2)` gives an average with 2 decimals.

```python
# TODO: your query for all of quakes
```

```python
# TODO: your query for mag >= 3
```

```python
# TODO: your query for mag >= 4
```

**(b)** Suppose the request had asked for magnitude 3 or more. Which of the three numbers would be different from the
ones of the whole table?

**(c)** Which stage decided the average of the report, and what must its sentence add?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** The whole table:

~~~python
%%sql
SELECT COUNT(*) AS n, ROUND(AVG(mag), 2) AS average, MAX(mag) AS largest
FROM quakes
~~~

~~~text
+------+---------+---------+
|  n   | average | largest |
+------+---------+---------+
| 7088 |   2.92  |   6.4   |
+------+---------+---------+
~~~

Magnitude 3 or more:

~~~python
%%sql
SELECT COUNT(*) AS n, ROUND(AVG(mag), 2) AS average, MAX(mag) AS largest
FROM quakes
WHERE mag >= 3
~~~

~~~text
+------+---------+---------+
|  n   | average | largest |
+------+---------+---------+
| 2257 |   3.35  |   6.4   |
+------+---------+---------+
~~~

Magnitude 4 or more:

~~~python
%%sql
SELECT COUNT(*) AS n, ROUND(AVG(mag), 2) AS average, MAX(mag) AS largest
FROM quakes
WHERE mag >= 4
~~~

~~~text
+-----+---------+---------+
|  n  | average | largest |
+-----+---------+---------+
| 140 |   4.41  |   6.4   |
+-----+---------+---------+
~~~

**(b)** The count and the average: 2,257 in place of 7,088, and 3.35 in place of 2.92. The maximum stays at 6.4, because the
largest earthquake passes the higher minimum too.

**(c)** **Capture**, when we asked for magnitude 2.5 or more. The average says more about the minimum we asked for than about the
earthquakes. The sentence must give that minimum beside the average: "among those of magnitude 2.5 or more, the average
was 2.9". The smaller ones are not in the table, and no query can recover them.
</details>
<!-- #endregion -->

### Exercise 3: The same failure, the other way round

In Step 5 the load went from the newest event to the oldest. Now make the same load fail with the oldest first, and find
out what it spoils.

Make `late` with `load`, without a transaction, from this table, and print its `summary`:
`quakes.sort_values("time", ignore_index=True)`.

```python
# TODO: make late and print its summary
```

**(a)** Compare `late` with `quakes`, as in Step 5:\
`print(*late.sql("SELECT ... FROM loaded ...").fetchone())`\
Which of these three are right in `late`: the largest magnitude, the day with most events, the count of August (`'2020-08'`)?

```python
# TODO: your queries for (a)
```

**(b)** What would someone who has only `late` conclude about the end of the year?

**(c)** Write the check that finds the problem. Complete the blanks.

```python
# n = late.sql("____").fetchone()[0]
# if ____:
#     print("the load stopped early; events missing:", ____)
# else:
#     print("nothing shows that the load stopped early")
```

**Hint for (c):** the number that the service announced is in `saved["metadata"]`, as you saw in the Setup.

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
late = load(quakes.sort_values("time", ignore_index=True), together=False)
print(summary(late))
~~~

~~~text
6000 events, 2019-12-28 to 2020-08-16, largest 6.4
~~~

**(a)** The `summary` already gives the largest, 6.4. The other two, first in `late` and then in `quakes`:

~~~python
print(*late.sql("SELECT day, COUNT(*) AS n FROM loaded GROUP BY day ORDER BY n DESC LIMIT 1").fetchone())
print(*con.sql("SELECT day, COUNT(*) AS n FROM quakes GROUP BY day ORDER BY n DESC LIMIT 1").fetchone())
print(*late.sql("SELECT COUNT(*) FROM loaded WHERE month = '2020-08'").fetchone())
print(*con.sql("SELECT COUNT(*) FROM quakes WHERE month = '2020-08'").fetchone())
~~~

~~~text
2020-01-07 207
2020-01-07 207
182
292
~~~

The largest and the day with most events are right, because January arrived whole. August is wrong: 182 in place of 292,
because the load stopped on August 16.

**(b)** That the earthquakes stopped in the middle of August. The table has no row after that day, and a missing row does
not say why it is missing.

**(c)**

~~~python
n = late.sql("SELECT COUNT(*) FROM loaded").fetchone()[0]
if n < saved["metadata"]["count"]:
    print("the load stopped early; events missing:", saved["metadata"]["count"] - n)
else:
    print("nothing shows that the load stopped early")
~~~

~~~text
the load stopped early; events missing: 1088
~~~

The comparison works because each row is one of the events that the service announced. Read the other message with care:
with equal numbers, nothing shows that the load stopped, but the count does not look at what the rows say.
</details>
<!-- #endregion -->

## Summary

- **Capture:** a request to a web API is an address with conditions. Compare what arrived with what the answer announces,
  and write down the date.
- **Process:** JSON nests objects, and a path for each column turns each event into one row. The clock that gives the day
  changed the answer, with no error.
- **Analyze:** say the question in words, and find the clause that each word becomes. The minimum in the `WHERE`, or in the
  request, is part of the answer.
- **Store:** a load that fails halfway without a transaction can leave a table that still answers, and some of its answers
  are wrong. With a transaction, all the changes are made, or none.
- **Archive:** keep the file, the note and the saved copy.
- In this lab each row was one earthquake, and each one had its `id`. Lesson 2 asks what a table needs so that a row can be
  told apart from all the others: a key.

# Lesson 1: The Data Lifecycle: From an Earthquake Catalog to an Answer

## Learning objectives

By the end of this lesson you will be able to:

- **Explain** the data lifecycle: (a) place a task in its stage, capture, store, process, analyze or archive; (b) say what a decision in one stage changes in the answers that come after it. *(Understand)*
- **Bring** data from a web API to a table: (a) write the request for the data a question needs, and check the answer; (b) turn nested JSON into one row for each thing counted. *(Apply)*
- **Answer** a question with a query on one table: (a) choose rows and their order; (b) total them by group. *(Apply)*
- **Distinguish** transactional from analytical work by what each operation needs, a few particular rows or a summary over many, and by what it cannot afford. *(Analyze)*
- **Diagnose** a failure in the data: (a) name the ACID promise that prevents it, or say that none does; (b) find that a load is incomplete, and which answers it spoils. *(Analyze)*

> **Where this sits:** This is the first lesson of the course. It follows one set of data, the earthquakes around Puerto Rico in 2020, all the way from its source to an answer. The lessons after it take up the parts of that way one at a time, beginning with the tables.

> **Practice:** Lab --- The Data Lifecycle · · Exercises with solutions

> **In class and afterwards.** The class goes through sections 1 to 4, and starts the lab, Steps 1 to 4. The lab's Steps 5 and 6 and its three exercises are for later. **To read later** places the rest of the course on this lesson's map; the common errors and the exercises are for studying on your own.

## Why this matters

**Which day had the most earthquakes?** Early in 2020 the south of Puerto Rico shook for months. On which day were there most earthquakes of magnitude 3 or more? We have a table of the earthquakes around Puerto Rico, up to the end of 2020, so the question looks like one short query. Here is its answer, the two days with most:

``` text
+------------+----+
|  day_utc   | n  |
+------------+----+
| 2020-01-11 | 72 |
| 2020-01-07 | 70 |
+------------+----+
```

And here is the answer of a second query:

``` text
+------------+----+
|    day     | n  |
+------------+----+
| 2020-01-07 | 75 |
| 2020-01-11 | 74 |
+------------+----+
```

Both read the same file. The two queries are the same but for the day they group by: you will run them in Step 3 of the lab. The first says January 11, the second says January 7. Which one is right, and who decided?

Part of the answer to a question about data can be decided before anyone writes the query. This course is about the systems that take data from where it is born to an answer, and about how to choose them.

## 1. Five stages

**From the source to the archive.** Data passes through five stages, and each one has its own question:

1.  **Capture:** what do we ask for?
2.  **Store:** where is it safe?
3.  **Process:** what form does the question need?
4.  **Analyze:** what is the answer?
5.  **Archive:** what will someone need to understand it in ten years?

Together they are the **data lifecycle**. This is the way our earthquakes go through it. They come from the catalog of the U.S. Geological Survey (USGS), which anyone can ask over the web:

| Stage | What we do | What comes out |
|----|----|----|
| **Capture** | send a request to the catalog, for the earthquakes around Puerto Rico | the service's answer |
| **Store** | save every event of the answer, with the fields we use | the saved copy, 7,088 events |
| **Process** | make one row per event, and work out the day by Puerto Rico's clock | the table `quakes` |
| **Analyze** | ask for the busiest day | an answer |
| **Archive** | write a compact file, with a note of the request, its date and its license | a file and its note |

"Around Puerto Rico" means inside a box of latitudes and longitudes, so some of the events are near the Dominican Republic or the Virgin Islands.

*Figure: The data lifecycle, with what comes out of each stage for our earthquakes.*

Read the dotted arrow too. The work is not a straight line: an answer brings a new question, and a new question may need data that we did not ask for the first time.

### A decision that changes the answer

"Day" needs a clock. The catalog gives its times in **UTC**, the world's reference clock. In Puerto Rico it is 4 hours less, all year. So an event from the first four hours of a UTC day, midnight to 4 in the morning, belongs to the **day before** in Puerto Rico.

Take the largest earthquake of the table, of magnitude 6.4. By UTC it was at 08:24:27 on January 7; by Puerto Rico's clock, at 04:24:27 on January 7. It is the same day by both. Now take another, of magnitude 4.2. By UTC it was at 00:59:49 on January 8; by Puerto Rico's clock, at 20:59:49 on January 7. This one changes day. Enough events change day for the first two places to change hands:

| Day, magnitude 3 or more | By UTC | By Puerto Rico's clock |
|--------------------------|--------|------------------------|
| 2020-01-07               | 70     | **75**                 |
| 2020-01-11               | **72** | 74                     |

That is why the two queries of the beginning disagree. Which clock is right depends on the question. For "which day did people live through?", it is Puerto Rico's. To compare with another country's catalog, it is UTC. Both answers are right if the page says which clock it used.

In which stage was this decided? Here, in **process**: the saved copy holds every hour of the two days by either clock, so one line changes the clock. But in a request for one day, the clock is chosen in **capture**. Ask the service for January 7 by UTC, and the last four hours of Puerto Rico's January 7 are not in the answer, nor in any later stage.

Neither choice gives an error. Both queries run, and both give a table that looks right. Every time you count by day, say whose day it is.

### Keep what you received

There are two kinds of decision here, and they do not weigh the same.

- **What was processed can be done again,** if the raw data was kept. Changing the clock is one line of code.
- **What was not captured is not in the table.** Our request asked for magnitude 2.5 or more. No query on this table can say how many smaller earthquakes there were.

So there are three things to do with data that arrives: **keep what you received, do not change it in place, and write down the request.**

Our saved copy has every event the service sent, all 7,088, in the service's shape and order. Beside it there is a note with the request, its date and the license. It does not have every field: we kept the ones we use, 1.9 MB of the 5.1 MB received. That was a decision too. A field we dropped can only be had by asking again, and the catalog may have changed since then.

Exercise 2 of the lab tries a smaller request, so you can see what it does to an average.

## 2. From a request to an answer

**A question for a service.** A **web API** is a service that answers programs. A program asks it with a web address, made of the service, a `?`, and then conditions of the form `name=value` joined by `&`. This is the request that Step 1 of the lab sends, with one condition on each line so that it can be read:

``` text
https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson
    &minmagnitude=2.5
    &minlatitude=17
    &maxlatitude=19.5
    &minlongitude=-68.5
    &maxlongitude=-64.5
    &starttime=2020-01-07
    &endtime=2020-01-08
```

Part by part:

| Part | What it asks |
|----|----|
| `format=geojson` | the form of the answer: GeoJSON, which is JSON with places on the map |
| `minmagnitude=2.5` | magnitude 2.5 or more |
| the two latitudes and the two longitudes | the box around Puerto Rico |
| `starttime=2020-01-07` | from January 7, at midnight |
| `endtime=2020-01-08` | to January 8, at midnight |

This service takes a time without a zone as UTC. An hour goes after a `T`, as in `2020-01-07T04:00:00`; a date alone means its midnight. So `endtime=2020-01-08` is a limit, not a second day: the day asked for is January 7, by UTC.

**A condition that you leave out takes the service's default.** Here, no `endtime` means "until now", and no limits of latitude and longitude mean the whole world. You may still get an answer, but to a larger question than yours.

The service also protects itself: it refuses a request whose answer would have more than 20,000 events. And it announces how many events an answer has, in a field called `count`. Compare that number with what you received.

**The answer is nested.** What comes back is **JSON**, a text made of two kinds of container, one inside another. An **object**, in braces, holds values by name. A **list**, in brackets, holds values by position. This is one event of the answer, the earthquake of magnitude 6.4, as Step 2 of the lab prints it:

``` text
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
```

You reach a value by its **path**, from the outside in:

- The magnitude is in the object `properties`, under the name `mag`: 6.4.
- The depth is in the object `geometry`, in the list `coordinates`, in the third place: 6 km. A list has no names to help you. You have to know that the order is longitude, latitude, depth. In Python, this path is `event["geometry"]["coordinates"][2]`: positions are counted from 0, so the third place is `[2]`.
- The time is in `properties`, under `time`: 1578385467370. It counts the milliseconds since 1970 began, by UTC. It is 08:24:27 on January 7, 2020 by UTC, and 04:24:27 by Puerto Rico's clock.

### What is one row?

JSON can nest; a table is flat. Before making one, say **what one row is**. Here, one row is one earthquake. Then each column is one path, the same path in every row, or is computed from one. This is the same event as a row of the table `quakes`:

| Column | Value | Where it comes from |
|----|----|----|
| `id` | pr2020007007 | `id` |
| `time_utc` | 2020-01-07 08:24:27 | `properties`, `time`, to the second |
| `mag` | 6.4 | `properties`, `mag` |
| `depth_km` | 6 | `geometry`, `coordinates`, third place |
| `place` | 4 km SSE of Indios, Puerto Rico | `properties`, `place` |
| `time` | 2020-01-07 04:24:27 | `time_utc`, 4 hours less |
| `day_utc` | 2020-01-07 | the day of `time_utc` |
| `day` | 2020-01-07 | the day of `time` |
| `month` | 2020-01 | the month of `time`, as text |

Four columns come straight from a path: `id`, `mag`, `depth_km` and `place`. The other five come from the event's time. What the table leaves out, such as the number of reports from people who felt it (`felt`) or the type of magnitude (`magType`), is still in the saved copy.

Another question could need another row. If one row were one **report** from a person who felt the shaking, this earthquake would fill many rows, and counting rows would count reports, not earthquakes. Totals would change too. A number that belongs to the earthquake, such as its number of reports, would be copied onto each of those rows. An earthquake with 3 reports would fill three rows, each one saying 3. Add up that column, and the sum is 9, not 3: the number is counted once for each copy.

### The order in which a query works

Once there is a table, SQL asks it questions. Take a small one that you can follow by hand. The table `six` has six events chosen from January 10 to 12; they are not whole days.

| day        | mag |
|------------|-----|
| 2020-01-10 | 5.2 |
| 2020-01-10 | 4.8 |
| 2020-01-11 | 5.9 |
| 2020-01-11 | 5.2 |
| 2020-01-11 | 4.6 |
| 2020-01-12 | 4.9 |

In `six`, which day has the most events of magnitude 5 or more, and how large was its largest?

``` sql
SELECT day, COUNT(*) AS n, MAX(mag) AS largest
FROM six
WHERE mag >= 5
GROUP BY day
ORDER BY n DESC
LIMIT 1
```

You write `SELECT` first, but the query does not work in that order. It works `FROM`, `WHERE`, `GROUP BY`, the totals of `SELECT`, `ORDER BY`, `LIMIT`. Follow the six rows through it:

1.  `FROM six` starts with the 6 rows.

2.  `WHERE mag >= 5` leaves 3 rows: one of January 10 and two of January 11.

3.  `GROUP BY day` puts them in two groups, one for each day that still has rows.

4.  `SELECT` computes the totals of each group.

5.  `ORDER BY n DESC` puts the largest count first:

    | day        | n   | largest |
    |------------|-----|---------|
    | 2020-01-11 | 2   | 5.9     |
    | 2020-01-10 | 1   | 5.2     |

6.  `LIMIT 1` keeps the first one: January 11, with 2 events, the largest of magnitude 5.9.

Three things follow from that order.

**A group with no rows left is not in the result.** January 12 had one event, of magnitude 4.9. `WHERE` removed it, so there was nothing to make a group with. January 12 is absent: it is not there with a 0. Without the `WHERE`, it has its row:

| day        | n   |
|------------|-----|
| 2020-01-11 | 3   |
| 2020-01-10 | 2   |
| 2020-01-12 | 1   |

**`WHERE` cannot use a total.** When `WHERE` works, there are no groups yet, so there is no `n` to compare with anything.

**A tie at the `LIMIT` needs a rule.** Suppose that two days had shared the first place. `LIMIT 1` would keep one of them, and nothing in this query decides which. With `ORDER BY n DESC, day` the tie is settled: the earlier day comes first.

**A few more words for your queries.** Besides `COUNT` and `MAX`, there are the totals `SUM`, `AVG` (the average) and `MIN`; `ROUND(x, 2)` rounds a number to two decimals. In the `WHERE`, `AND` joins two conditions that a row must meet, both of them, and `<>` means "not equal". A text or a date goes in single quotes, as `'2020-01-11'`.

Step 4 of the lab goes from questions to queries like this one, on the whole table.

## 3. Two kinds of work

**Many small changes, a few large questions.** The same data can be asked to do two very different jobs.

- **Transactional** work is made of many small operations. Each one reads or writes a few particular rows, often at the same moment as others, and each one must be saved right.
- **Analytical** work is made of fewer questions. Each one goes through many rows to give a summary.

You will also meet them by their usual names, OLTP (online transaction processing) and OLAP (online analytical processing).

The earthquake catalog does both. At the network that records the earthquakes, an event is written, and its record may be corrected later. The record of the magnitude 6.4 earthquake, of January 7, 2020, was last changed on 2025-12-22. Correcting one record needs one particular row: that is transactional work. Our question about the busiest day is the other kind: it goes through all 7,088 rows to give one short table.

Since the catalog changes, our copy is a photograph. Of our 7,088 records, 3,849 were last changed more than 30 days after the earthquake, and the catalog goes on changing after we take the copy.

**Reading or writing does not decide it.** Looking up one earthquake by its `id` only reads, and it is transactional: it needs one particular row. Nor does every job fit one of the two. Loading our whole copy writes many rows, and gives no summary: a **bulk load** is neither typical case. Ask what the operation needs: a few particular rows, or a summary over many.

### Which system for which job

A system is chosen for a job, so describe the job first: its kind of work, and **what it cannot afford**. Here is the start of a table that the course builds. Each module extends it; keep your own copy and add to it.

| The job | Workload | What it cannot afford | System |
|----|----|----|----|
| Record each earthquake and correct it | transactional | a change lost or half made | PostgreSQL, module 1 |
| Find the busiest days of a year | analytical | an answer from incomplete data | DuckDB, this lab and module 2 |
| Enroll a student in a course section | transactional | the same seat given twice | PostgreSQL, module 1 |

The choices in the last column are announced here, without a reason yet. Module 2 puts those choices to the test and measures them. Exercise 7 of the exercise page adds two rows.

## 4. What a database promises

**A load that stops halfway.** Step 5 of the lab loads our 7,088 events into a new database, and makes the connection fail on purpose after 6,000. It does it twice:

``` text
without a transaction: 6000 events, 2020-01-11 to 2020-12-31, largest 5.4
with a transaction:    0 events
```

Look at the first line. The table is there and answers queries, with no error. But the service sends the newest events first, so what is missing is the **beginning**, the earthquake of magnitude 6.4 included. Ask this table for the day with most events of any magnitude, and it says January 12, with 113. The whole table says January 7, with 207.

**An incomplete table does not look incomplete.** This one has 85% of the data, and its wrong answers look like any other answer.

The second line is the remedy. A **transaction** is a group of changes that the database treats as one. If something fails before the end, none of them stays. The table has 0 events, nobody takes it for a full one, and the load is repeated.

What shows the problem when there was no transaction? The count. Each row of this table is one event of the service's answer, and the service announced 7,088. The table has fewer, so something went wrong.

The comparison works in one direction. A different number shows a problem. An equal number only says that nothing shows that the load stopped early.

### Four promises

All or nothing is the first of four promises that a database can make about a transaction. Their initials make the word **ACID**:

- **Atomicity:** all the changes of a transaction are made, or none.
- **Consistency:** a transaction that would break a rule declared in the database is refused.
- **Isolation:** a transaction does not work with another's unfinished changes.
- **Durability:** once the database confirms a transaction, a crash or a power failure does not undo it.

See what each one is for. Someone buys 2 copies of a book. That is **two changes**: the new order is saved, so the number of orders goes from 3 to 4; and the stock of the book goes from 5 copies to 3. Both belong to one transaction.

| Promise | What can happen without it |
|----|----|
| **Atomicity** | The server stops between the two changes. The order is saved, and the stock is still 5. |
| **Consistency** | In place of this order, one for 6 copies is accepted. The stock is now -1, though a rule says that it cannot be negative. |
| **Isolation** | A report reads between the two changes. It finds the new order, 4 in all, with the old stock, 5. |
| **Durability** | The buyer sees "confirmed". The power fails, and after the restart there is no order. |

Atomicity and isolation are easy to confuse, since in both someone finds the order without its change of stock. The difference is the cause. In the first, **the work was cut short**, and the data stays half changed. In the second, the work would have finished well, and **someone else looked too early**.

### What it does not promise

The four promises are about **changes**, not about the truth. If someone types the magnitude of an earthquake wrong, the wrong number is saved as safely as the right one. The database checks only the rules it was given, and giving it good ones is the subject of the next lessons.

Nor do all the places where we keep data make these promises. A file, or a list in Python, promises none of this by itself when a program stops while it writes. And our lab's database lives in memory: it has transactions, but when the session ends, everything in it is gone. Durability needs a database that writes to disk. That will be PostgreSQL, from Lesson 7.

In the lifecycle, then, ACID protects one stage: **store**. An error of capture or process that breaks no declared rule goes through it untouched. If the request asked for the wrong day, the wrong day is what gets stored, safely.

## To read later

**The course on the lifecycle.** Each module of the course works on some of the stages:

| Module | Stage | What it adds |
|----|----|----|
| 1 | store | Tables that keep the data right, in PostgreSQL. |
| 2 | analyze | Questions that go through many rows, in DuckDB. |
| 3 | store | Data that does not fit in rows, and data on several servers, in MongoDB. |
| 4 | store and analyze | The same work from inside an application: how a program writes and reads, safely, with Redis and Python. |
| 5 | capture and analyze | Text as data, and the final project. |

Archive has no module of its own. Step 6 of the lab does it, with a compact file and the note that explains it.

## Common errors

1.  **Grouping by day without saying whose day.** The busiest day for magnitude 3 or more changes with the clock. Write the clock beside the answer.
2.  **Changing the saved file in place.** Then nothing can be done again from the start. Leave the file as it was saved, and put each change in the code that reads it.
3.  **Taking an answer without an error for a complete one.** The table with 6,000 events still answered our questions. Compare the number of rows with the number announced.
4.  **Reading a day's absence as "0 earthquakes".** In a `GROUP BY` result without `LIMIT`, a missing day says that no row of the table for that day passed the `WHERE`. The table may be incomplete.
5.  **Calling transactional everything that writes, and analytical everything that reads.** Looking up one row is transactional. A bulk load is neither typical case. Ask for the rows the operation needs: a few particular ones, or many for a summary.

## A frequent question

**"Why SQL, if pandas does the same?"** For one person, with one file that fits in memory and one question, often either will do. The lab uses both: pandas to make the table, and SQL to ask it questions.

The difference appears with the rest of the lifecycle: many people writing at once, a failure halfway, data larger than the memory, the same question asked from another program. A DataFrame lives inside one program, and ends with it. A database saved to disk, or on a server, outlives the program that wrote it, and can answer many others. Which one is faster is another matter: module 2 measures it.

## Exercises

- In the lab, after its six steps, you have three tasks: the largest earthquakes and the busiest days *after January* (Exercise 1), *another request, another average* (Exercise 2), and *the same failure, the other way round* (Exercise 3).
- In the exercises with solutions, all of them to do by hand:
  - *From the source to the table* (Exercises 1 to 3): the stages of an online shop's tasks, a request for one day in July, and orders nested inside an answer.
  - *Questions for one table* (Exercises 4 to 6): follow a query, find the town that buys most, and find the three largest orders.
  - *Work and promises* (Exercises 7 to 9): classify six operations, diagnose five mornings at a clinic, and find what an incomplete load spoils.
  - *In another place* (Exercise 10): a well that ran low.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Data lifecycle** | to place a task, and to see which later answers a decision can change | capture, store, process, analyze, archive |
| **Web API** | to capture data from a service; a condition left out takes the default | service, `?`, `name=value`, joined by `&` |
| **JSON** | to read a nested answer; before making a table, say what one row is | a path, from the outside in: `properties`, then `mag` |
| **Order of a query** | to follow a query by hand, or to see why a group is missing | `FROM`, `WHERE`, `GROUP BY`, totals of `SELECT`, `ORDER BY`, `LIMIT` |
| **Transactional work** | many small operations, each on a few particular rows, each saved right | look up, record or correct one earthquake |
| **Analytical work** | fewer questions, each over many rows, for a summary | the busiest day of the year |
| **Transaction** | changes that must be made together, such as an order and its stock, or a whole load | all of them, or none |
| **ACID** | to name what a database promises when something fails; not that the data is true | atomicity, consistency, isolation, durability |

## Key points

- A decision in one stage can change the answers that come after it, with no error: what was asked for, whose clock marks the day. What was not captured is not in the table, however good the query is. What was processed can be done again if the raw data was kept.
- A query on one table works in this order: FROM, WHERE, GROUP BY, the totals in SELECT, ORDER BY, LIMIT. A row that WHERE removes is in no group, and a group with no rows left does not appear in the result, not even as 0.
- A database can load many rows as one transaction: all of them or none. Without one, a load that fails halfway can leave a table that still answers queries, with no error to warn you. When each row is one of the records the source announced in that same answer, compare the two counts: if they differ, something is wrong.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **To practice SQL on one table:** SQLBolt, lessons 1 to 4 and 10 to 12, short and in the browser; and Select Star SQL, an interactive book whose data is about people executed in Texas.
- **DuckDB's introduction to SQL:** SQL Introduction, the same language in the system that the lab uses.
- **The service of this lesson:** the USGS earthquake service, with every condition that a request can have, and its defaults.
- **Transactions:** PostgreSQL's tutorial, Transactions, with a bank as its example.

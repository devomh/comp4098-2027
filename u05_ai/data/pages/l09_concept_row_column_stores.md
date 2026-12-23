# Lesson 9: Row Stores and Column Stores: Storage Layouts, Compression and Vectorized Execution

## Learning objectives

By the end of this lesson you will be able to:

- **Count** the pages a question touches in a row store and in a column store: (a) a question that reads some columns of every row; (b) one whole row, read or added. *(Apply)*
- **Encode** a column and weigh the result: (a) with a dictionary: the dictionary, each row's code, and the bytes before and after; (b) as runs, in a given order of the rows, and how another order changes them. *(Apply)*
- **Compare** a row at a time with vectorized execution: (a) count the steps each takes for $n$ rows and vectors of $v$ values; (b) read a measurement of both: what it shows, its control, and what it does not show. *(Analyze)*
- **Choose** a store for a workload: (a) sort its operations into transactional and analytical by the rows and columns each touches; (b) decide, from counts and measurements, which store, which order of the rows and which encoding serve it, and name what the choice costs. *(Evaluate)*

> **Where this sits:** the first lesson of Module 2. Module 1 designed the university's tables, and Lessons 7 and 8 wrote and changed them in PostgreSQL. This lesson looks under the tables, at how the same values are laid out in storage; Lesson 10 queries files with DuckDB.

> **Practice:** Lab --- Row and column stores · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters, parts 1 to 4, and the lab's Setup and Steps 1 and 3. The lab's Steps 2, 4 and 5, its two exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

Lesson 8 changed the university's rows a few at a time, the transactional work of Lesson 1; this lesson asks how a table is stored for that work and for the other kind, the analytical questions that go through every row.

## Why this matters

**One table, two layouts.** Lesson 1 started a table, *Which system for which job*, with three rows:

| The job | Workload | What it cannot afford | System |
|----|----|----|----|
| Record each earthquake and correct it | transactional | a change lost or half made | PostgreSQL, module 1 |
| Find the busiest days of a year | analytical | an answer from incomplete data | DuckDB, this lab and module 2 |
| Enroll a student in a course section | transactional | the same seat given twice | PostgreSQL, module 1 |

The last column was announced without a reason, with a promise: Module 2 puts those choices to the test and measures them. Here is the first test. The lab writes Lesson 1's 7,088 earthquakes twice, once as rows and once as columns. The same values, laid out two ways, cost a question very different numbers of pages: the average magnitude reads 83 pages of the rows and 5 pages of the columns; the main shock's whole row reads 1 page of the rows and 8 of the columns. Neither layout wins both.

This lesson counts those pages, first by hand on eight earthquakes, then on the real files, and then measures. Its question: **which layout for which job, and how do we know?**

## 1. Transactional and analytical work (OLTP and OLAP) in two layouts

### What each kind of work touches

Lesson 1 told the two kinds of work apart by what they need. Here we say it by what they touch. A **transactional** operation touches a few rows, usually whole: it records one earthquake, or reads everything about one. An **analytical** question touches many rows, usually only a few of their columns: an average, a count by day.

Our example for the whole lesson is small enough to count by hand: the eight earthquakes of January 7, 2020 between 04:19:03 and 04:47:33, Puerto Rico's clock, every event of Lesson 1's copy in that window, in order of time. Row 3 is the main shock, magnitude 6.40.

| Row | `id`         | `mag` | `mag_type` | `depth_km` | `net` |
|----:|--------------|------:|------------|-----------:|-------|
|   1 | pr2020007062 |  2.60 | md         |          7 | pr    |
|   2 | pr2020007059 |  2.61 | md         |          9 | pr    |
|   3 | pr2020007007 |  6.40 | mw         |          6 | pr    |
|   4 | us70006vmc   |  5.00 | mb         |         10 | us    |
|   5 | us60007c6s   |  4.60 | ml         |         10 | us    |
|   6 | us70006vm9   |  5.60 | mww        |         10 | us    |
|   7 | us60007c6f   |  3.70 | ml         |      15.41 | us    |
|   8 | usa0006blz   |  2.90 | ml         |         10 | us    |

Four questions on these rows, each with the rows and the columns it needs:

| Question                      | Rows  | Columns      | Work          |
|-------------------------------|-------|--------------|---------------|
| the average magnitude         | all 8 | `mag`        | analytical    |
| the average magnitude by net  | all 8 | `mag`, `net` | analytical    |
| everything about pr2020007007 | 1     | all five     | transactional |
| a ninth earthquake added      | 1     | all five     | transactional |

The second gives pr 3.87 and us 4.36: the three pr magnitudes add to 11.61, and $11.61 / 3 = 3.87$; the five us magnitudes add to 21.80, and $21.80 / 5 = 4.36$. To give those two numbers it read two of the five columns of every row, and used nothing else. The two transactional operations are the opposite: one row, all of it.

### Pages

A database does not read or write one value at a time. It stores a table in **pages**, blocks of a fixed size, and reads or writes a whole page at a time. PostgreSQL's page holds 8,192 bytes (its documentation, Database Page Layout). So reading one value means reading its whole page, and we count what a question costs in storage in **pages read**, and a change in **pages written**.

Our example has 8 rows, 5 columns, 10 values a page. Its $8 \cdot 5 = 40$ values fill at least $40 / 10 = 4$ pages. How many they fill, and which page holds what, depends on the layout.

### Rows together or columns together

A **row store** keeps each row's values together, the rows one after another in its pages. A **column store** keeps each column's values together, each column in pages of its own. Both hold the same values; each value has other neighbours.

Our eight earthquakes both ways, a page of 10 values:

- **Row store:** a row is 5 values, so a page holds 2 whole rows. Page 1 holds rows 1 and 2, page 2 rows 3 and 4, page 3 rows 5 and 6, page 4 rows 7 and 8: 4 pages, all full.
- **Column store:** each of the five columns gets a page of its own, 8 of its 10 places used: 5 pages.

*Figure: The eight earthquakes in pages of 10 values: a row store in 4 pages, a column store in 5. Each value has its column's colour on both sides.*

Follow one colour. The magnitudes (blue) sit on every page of the row store, one value in each row; in the column store they fill one page by themselves. Follow one row instead: the main shock, pr2020007007, is all on page 2 of the row store, and spread over all five pages of the column store. The same 40 values; only their neighbours change.

Real systems use both. **PostgreSQL is a row store; DuckDB is a column store.**

### Counting the pages

Take the four questions to the two layouts of the figure, and count the pages each one touches.

| Question                      |      Row store |    Column store |
|-------------------------------|---------------:|----------------:|
| the average magnitude         |   4 pages read |     1 page read |
| the average magnitude by net  |   4 pages read |    2 pages read |
| everything about pr2020007007 |    1 page read |    5 pages read |
| a ninth earthquake added      | 1 page written | 5 pages written |

Row by row:

- **The average magnitude.** The row store has a magnitude on each of its 4 pages, so it reads all 4: 40 values read, 8 of them used. The column store reads page 2, the magnitudes, and nothing else.
- **By net.** The row store again reads all 4 pages; the column store reads the pages of `mag` and `net`, 2.
- **Everything about pr2020007007.** Row 3 is on page 2 of the row store: 1 page, once we know which page it is on. In the column store its five values are on five pages, one in each column's page: 5.
- **A ninth earthquake.** The row store's last page is full (rows 7 and 8, 10 values), so the new row goes, whole, on a new page: 1 page written. In the column store each column's page has 2 free places, and each gets one of the new row's five values: 5 pages written.

**The rule in words.** A row store keeps whole rows in a page. A question that reads $k$ of a table's $c$ columns for every row reads every page of the row store, and only the pages of those $k$ columns in a column store. One whole row, read once its page is known or added, touches 1 page of the row store, and a page of each of the $c$ columns of the column store: 1 page against $c$.

**The same in symbols.** A table of $n$ rows and $c$ columns, values of $w$ bytes, pages of $P$ bytes. A row takes $c\,w$ bytes, so a page of the row store holds $\lfloor P/(c\,w) \rfloor$ whole rows ($P/(c\,w)$ rounded down), and the rows fill

$$
\left\lceil \frac{n}{\lfloor P/(c\,w) \rfloor} \right\rceil \text{ pages} \qquad \text{($n$ over the rows a page holds, rounded up)}.
$$

When the widths differ, $c\,w$ is the sum of a row's widths. One column of the column store fills $\lceil n\,w / P \rceil$ pages ($n\,w/P$ rounded up). In our example values are counted one by one, so $w = 1$ and $P = 10$, with $n = 8$ and $c = 5$:

$$
\begin{aligned}
\left\lfloor \frac{P}{c\,w} \right\rfloor &= \left\lfloor \frac{10}{5} \right\rfloor = 2 \text{ rows a page}\\[6pt]
\left\lceil \frac{n}{2} \right\rceil &= \left\lceil \frac{8}{2} \right\rceil = 4 \text{ pages of the row store}\\[6pt]
\left\lceil \frac{n\,w}{P} \right\rceil &= \left\lceil \frac{8}{10} \right\rceil = 1 \text{ page a column, 5 for the five columns}
\end{aligned}
$$

The average magnitude has $k = 1$: 4 pages against 1. By net, $k = 2$: 4 against 2.

**Large and small tables.** On a large table, the $k$ columns' pages are about those columns' share of the bytes: most pages are full in both layouts. On a small one, where each column rounds up its own last page, the column store can read as many pages or more. Our example shows it with a question that reads all five columns of every row: 5 pages of the column store against 4 of the row store, one page more, because each column's page is part empty.

**The real files.** The lab writes the 7,088 earthquakes twice in `/tmp/layouts/`: **the row file**, `rows.csv`, one line a row, and **the column files**, `columns/mag.txt` and the rest, one file a column. They are a model of the two layouts, not how PostgreSQL or DuckDB write their files. Step 1 of the lab counts their pages:

``` python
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

``` text
rows.csv       677,358 bytes  83 pages
id.txt          90,876 bytes  12 pages
time.txt       141,760 bytes  18 pages
day.txt         77,968 bytes  10 pages
mag.txt         33,924 bytes   5 pages
mag_type.txt    21,288 bytes   3 pages
depth_km.txt    32,768 bytes   4 pages
net.txt         21,264 bytes   3 pages
place.txt      257,466 bytes  32 pages
```

This model counts a file's pages as `pages(path)`: its bytes over 8,192, rounded up. The values are text, of different widths, and a line may cross a page's end. The average magnitude reads every line of the row file, all 83 pages, to use one value of each; from the column files it reads `mag.txt` alone, 5 pages.

Step 2 of the lab finds the pages that hold the main shock's whole row:

``` python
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

``` text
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
```

The lab numbers rows and pages from 0, as Python counts, while our example numbers its pages from 1: `[76]` is the 77th page of the row file. The main shock's whole row is on 1 page of the row file, and on 8 pages of the column files, one in each. Finding which page holds the row without reading the others is an index's work (see To read later); the count assumes it is known.

## 2. Compressing a column

### Why a column compresses

**Compression** tries to store the same values in fewer bytes; an encoding can also make a column larger, as we will see. When it saves bytes, the values fill no more pages than before, and fewer pages once the saving reaches a page's bytes. A column's values have one type and one meaning, side by side, and they are often alike or repeated. So a column store compresses each column apart.

Step 3 of the lab tries it on the real files, compressed by zlib, the method zip files use:

``` python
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

``` text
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
```

Compressed one by one, the columns took 87,952 bytes; the rows, compressed whole, 111,968. That comparison is fair because only the layout changed: the same values, the same compressor. The other layout is the **control**.

The column that shrank most is `day`, 78.7 times; the one that shrank least is `mag`, 3.6 times. The last two lines say why. The copy is in order of time, so each day's rows sit side by side: about a year of days, 370 of them, and 6,718 rows equal to the row before, so $7{,}088 - 6{,}718 = 370$ rows start a new day: each day's rows come one after another, in one stretch. A magnitude rarely equals its neighbour: `mag` has 184 distinct values, and only 131 of its 7,088 rows equal the one before.

### Dictionary encoding

**Dictionary encoding** stores each distinct value of a column once, in a **dictionary**, and for each row a **code**: the value's number in the dictionary, counted from 0. A value is stored once and pointed to: one fact, one place.

Our example's `net` has two values. In order of first appearance, pr gets code 0 and us code 1:

| Dictionary | Code |
|------------|-----:|
| pr         |    0 |
| us         |    1 |

The eight rows' codes are 0, 0, 0, 1, 1, 1, 1, 1. As it is, `net` is 8 values of 2 bytes, 16 bytes. Encoded, it is the dictionary's 4 bytes and 8 codes of 1 byte:

$$
\begin{aligned}
\text{as it is: } 8 \cdot 2 &= 16 \text{ bytes}\\[6pt]
\text{encoded: } 2 + 2 + 8 \cdot 1 &= 12 \text{ bytes}
\end{aligned}
$$

It shrinks, from 16 to 12 bytes.

Our example's `mag_type` has five values among its eight rows:

| Dictionary | Code |
|------------|-----:|
| md         |    0 |
| mw         |    1 |
| mb         |    2 |
| ml         |    3 |
| mww        |    4 |

Its codes are 0, 0, 1, 2, 3, 4, 3, 3. As it is, seven values of 2 bytes and one of 3 (mww): 17 bytes. Encoded:

$$
\begin{aligned}
\text{as it is: } 7 \cdot 2 + 3 &= 17 \text{ bytes}\\[6pt]
\text{encoded: } 2 + 2 + 2 + 2 + 3 + 8 \cdot 1 &= 19 \text{ bytes}
\end{aligned}
$$

It grows, from 17 to 19 bytes: five values of eight repeat too little, and a value of 2 bytes is barely longer than a code of 1.

**The rule.** For a column of $n$ rows with $d$ distinct values, a code takes $b$ bytes: 1 byte while the dictionary has at most 256 values, 2 bytes while it has at most 65,536. Encoded, the column takes

$$
\text{the bytes of the } d \text{ values} \; + \; n\,b, \qquad \text{against the bytes of the } n \text{ values as they are.}
$$

It is smaller only when the first is the smaller number: when the values repeat many times and are longer than a code. A column whose values are all different only grows: its dictionary holds every value once, as the column did, and the codes come on top.

On the real copy, Step 3 of the lab encodes `net`, 7,088 rows:

``` python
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

``` text
dictionary: ['pr', 'us']   codes of rows 78 to 83: [0, 0, 1, 0, 0, 0]
net: 14,176 bytes as it is, 7,092 with a dictionary
```

The same rule: $7{,}088 \cdot 2 = 14{,}176$ bytes as it is, and $2 + 2 + 7{,}088 \cdot 1 = 7{,}092$ encoded, about half. These 14,176 bytes are the values alone: `net.txt`, 21,264 bytes in Step 1, also ends each of its 7,088 values with a line break of 1 byte, $14{,}176 + 7{,}088 = 21{,}264$.

A database makes this choice for each column. The lab writes the earthquakes into a DuckDB database file, only to ask what DuckDB stored (DuckDB itself is Lesson 10's). The query leaves out `id` and `place`: DuckDB's choice for those two changed from run to run (To read later, item 4).

``` python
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

``` text
time      BitPacking
day       BitPacking
mag       ALP
mag_type  Dictionary
depth_km  ALP
net       Dictionary
```

DuckDB chose a dictionary for `mag_type` and `net`, and other methods for the other four (To read later names them).

A code points to a value as a foreign key points to a row (Lesson 5): a reference, not a copy.

### Runs and the order of the rows

**Run-length encoding** stores a column as **runs**: each run is a value and the number of rows in a row, one after another, that hold it. Our example in order of time:

| `net`, its runs | `mag_type`, its runs |
|-----------------|----------------------|
| (pr, 3)         | (md, 2)              |
| (us, 5)         | (mw, 1)              |
|                 | (mb, 1)              |
|                 | (ml, 1)              |
|                 | (mww, 1)             |
|                 | (ml, 2)              |

`net` is 2 runs; `mag_type` is 6, and ml appears in two of them, because row 6 (mww) sits between rows 5 and 7.

**The order of the rows decides how many runs there are.** Sort the rows by `mag_type`, then by time: rows 4, 1, 2, 5, 7, 8, 3, 6. Now

| `mag_type`, its runs | `net`, its runs |
|----------------------|-----------------|
| (mb, 1)              | (us, 1)         |
| (md, 2)              | (pr, 2)         |
| (ml, 3)              | (us, 3)         |
| (mw, 1)              | (pr, 1)         |
| (mww, 1)             | (us, 1)         |

`mag_type` has one run a value, 5. But a table has one order: the same sort cut `net` from 2 runs into 5. For any column of $n$ rows and $d$ distinct values,

$$
d \le \text{runs} \le n,
$$

with $d$ when the rows are sorted by that column, and $n$ when no row holds the same value as the one before. Many runs cost room: a run keeps a value and its count, so a column cut into nearly $n$ runs takes more room as runs than as it is.

**A worked choice.** A job counts our earthquakes by `mag_type`. Which order should the table keep?

| Order of the rows        | Runs of `net` | Runs of `mag_type` |
|--------------------------|--------------:|-------------------:|
| in order of time         |             2 |                  6 |
| by `mag_type`, then time |             5 |                  5 |

By `mag_type`, then time serves it: `mag_type` in the fewest runs, one a value, so each count is one run. The cost is `net`, from 2 runs to 5: a job by net now meets each net in pieces. If the job were by net, keeping the order of time would serve it here.

On the real copy, in its saved order (by time, newest first), Step 4 of the lab counts the runs of `net`:

``` python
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

``` text
881 runs of net in the saved copy's order
the first three: [['pr', 80], ['us', 1], ['pr', 4]]
first row: 2020-12-31 21:15:42   last row: 2019-12-28 00:35:39
```

Two values, yet 881 runs: in order of time the two networks take turns. Between 2 runs and 7,088, the order decides; Exercise 2 of the lab chooses an order for the real copy.

## 3. A vector at a time

### A row at a time, or a vector

A database runs a query as a few steps. The average magnitude, for instance, is two: **read** `mag`, and **add**. Executed **a row at a time**, each step is called once for each row, and hands one value on. Executed with **vectorized execution**, each step takes a **vector**, up to $v$ values of one column, is called once for each vector, and then runs through the vector's values in one tight loop.

For $n$ rows, each step is called

$$
n \text{ times a row at a time}, \qquad \left\lceil \frac{n}{v} \right\rceil \text{ times vectorized ($n/v$ rounded up)}.
$$

Each call has work of its own besides the values it hands on: the call itself, and the step's checks. A row at a time pays that work $n$ times for each step; vectorized, $\lceil n/v \rceil$ times.

Our example's eight magnitudes, 2.60, 2.61, 6.40, 5.00, 4.60, 5.60, 3.70, 2.90, add to 33.41. With vectors of $v = 4$:

$$
\begin{aligned}
\text{a row at a time: } 8 \text{ calls of each step}, \quad 2 \cdot 8 &= 16 \text{ calls of both}\\[6pt]
\text{vectorized: } \left\lceil \frac{8}{4} \right\rceil = 2 \text{ calls of each step}, \quad 2 \cdot 2 &= 4 \text{ calls of both}
\end{aligned}
$$

The first vector holds 2.60, 2.61, 6.40, 5.00, the second 4.60, 5.60, 3.70, 2.90; the add step takes each vector in one call. Both steps together: 16 calls against 4.

PostgreSQL's executor works a row at a time: each time a step is called, it delivers one more row (its documentation, Executor). DuckDB's vectors hold 2,048 values. For our 7,088 rows,

$$
\begin{aligned}
\left\lceil \frac{7088}{2048} \right\rceil &= 4 \text{ vectors}\\[6pt]
7088 - 3 \cdot 2048 &= 944 \text{ values in the last}
\end{aligned}
$$

so each step is called 4 times instead of 7,088: 4 vectors, the last holding 944 values. A processor can also handle several values of one type at once, which a tight loop over a vector lets it do; we name it here and do not go further.

Either way the query **reads the same pages**: vectorized execution changes the work done for each value, not the pages read.

### Measure it, do not assume it

Fewer calls sound like less time, but a claim about speed is not settled by counting calls. It is **measured** on the data, beside its **control**: the other layout or method, on the same input and with the same answer. A time is taken several times, the best kept, and the claim is stated for what was measured.

Step 5 of the lab adds the 7,088 magnitudes in pandas two ways: a row at a time, with `itertuples`, and the column at once, with `quakes["mag"].sum()`:

``` python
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

``` text
the totals, unrounded: 20668.630000000063 20668.629999999997
the same total, rounded: True
a row at a time more than 10 times slower: True
```

How to read it:

- **What it shows.** On this data and this machine, adding a row at a time took more than 10 times as long as adding the column at once. `timeit.repeat` runs each one 5 times in a row (the column, 50), takes 5 such times, and the cell keeps the smallest, divided by the runs.
- **Its control.** The same data, and the same answer: both totals, rounded to 2 decimals, are equal. Only the method changed.
- **Why only a verdict.** A time is a fact of that machine, that data and that code. The cell prints whether the ratio passed 10, not the times, because on Colab or on your laptop the numbers would differ. A size is another matter: computed again by the same code, versions and data, it comes out the same (DuckDB's choice of a method, made on a sample, need not).
- **Why rounded.** Unrounded, the totals are 20668.630000000063 and 20668.629999999997, not equal: added in another order, the sums of decimal numbers differ in the last digits.
- **What it does not show.** PostgreSQL against DuckDB: both methods ran in pandas. Nor pages: the column was already in memory, and nothing was read from disk. Lesson 16 measures two databases.

## 4. Which store for which job

A row store serves transactional work, a column store analytical work, and the choice is made by what the job touches, counted or measured. Here is Lesson 1's table again, as it was, with one row added and a last column for the reason in pages. Add that column to your copy of the table, and fill it for the copy's other rows the same way, by what each job touches:

| The job | Workload | What it cannot afford | System | What the other store would cost |
|----|----|----|----|----|
| Record each earthquake and correct it | transactional | a change lost or half made | PostgreSQL, module 1 | a column store: a page of each column for each row added or read |
| Find the busiest days of a year | analytical | an answer from incomplete data | DuckDB, this lab and module 2 | a row store: reading every column to use one |
| Enroll a student in a course section | transactional | the same seat given twice | PostgreSQL, module 1 | a column store: a page of each column for the row added |
| Average magnitude by month of a year's earthquakes | analytical | an answer from incomplete data | DuckDB, a column store | a row store: reading every column to use two |

- **Record each earthquake and correct it.** Recording one adds one whole row: 1 page written in a row store, a page of each column in a column store. Correcting one first reads its whole row: the main shock's, 1 page of the row file against 8 of the column files. The value it changes then writes one page in either layout, so the reading and the adding decide: PostgreSQL, a row store.
- **Find the busiest days.** One column, `day`, of every row: a row store reads every page to use one value of each row. DuckDB, a column store.
- **Enroll a student.** One whole row added, as in the first row: PostgreSQL, a row store.
- **Average magnitude by month.** Two columns of every row, the date and the magnitude: a row store would read every column to use two. DuckDB, a column store.

**What a column store costs.** One row added writes a page of each column, and a correction reads a page of each column. So analysis is often run on a copy, loaded from the transactional tables, as Lesson 6's star was rebuilt from the normalized ones: the row store takes the small changes, and the column store the large questions.

## To read later

**Four more things.**

1.  **An index.** The counts above assume the row store knows which page holds a row. Finding it without reading the other pages is the work of an **index**, which we name here and do not teach.
2.  **Row groups.** DuckDB, and the Parquet files of Lesson 10, cut a table into groups of rows, and store each column apart inside a group: a mix of both layouts.
3.  **Other encodings.** Step 3's DuckDB cell printed two more names: BitPacking, bit packing (fewer bits for small numbers), and ALP (for decimals). For text there is also FSST.
4.  **DuckDB's choice moves.** DuckDB tries several methods on a sample of a column when it writes it, and for `id` and `place` its choice changed from run to run. That is why Step 3 prints six columns only.

## Common errors

1.  **"A column store reads fewer pages for every question."** Not for one whole row: the main shock's reads 1 page of the row file and 8 of the column files. A column store reads fewer pages when a question reads a few columns of every row of a large table.
2.  **A dictionary for every column.** Our example's `mag_type` grows, from 17 bytes to 19. A column whose values are all different only grows. Check that the values repeat and are longer than a code.
3.  **A count of runs without the order of the rows.** Our `net` is 2 runs in order of time and 5 sorted by `mag_type`. Say the order with the count.
4.  **One timing, or a timing of something else than the claim.** A time is taken several times, beside its control; and a pandas loop is not PostgreSQL: it says nothing about two databases.

## A frequent question

**Is pandas a column store?** In memory, pandas keeps each column's values together: `quakes["mag"]` is one array, its values one after another. That is a column layout in memory, without pages or disk. Its `sum()` on a column is vectorized; `itertuples()` builds rows from the columns, one at a time. Its `category` type stores a column as a dictionary and codes. A database adds pages on disk and transactions.

## Exercises

- In the lab, after its five steps, you have two tasks: *a dashboard's questions* (Exercise 1), where you count each question's pages, and *which order to keep* (Exercise 2), where you choose the order of the rows for the real copy.
- In the exercises with solutions, all to do by hand:
  - *Two kinds of work, two layouts* (Exercises 1 to 3): what each operation touches, eight sections of the university in pages, and all the enrollments.
  - *Compressing a column* (Exercises 4 and 5): dictionaries for the university, and runs in the enrollments.
  - *A vector at a time* (Exercise 6): vectors and a measurement.
  - *Judging a store* (Exercises 7 and 8): true or false, and an electric utility's meters.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Page** | what a question costs in storage | a fixed size (PostgreSQL: 8,192 bytes), read or written whole; a cost is pages read, a change pages written |
| **Row store, column store** | laying out a table | each row's values together, the rows one after another; or each column's values together, in pages of its own; the same values |
| **Pages a question touches** | choosing a layout | $k$ of $c$ columns of every row: every row-store page, the $k$ columns' pages in a column store; one whole row: 1 page against $c$ |
| **Compression** | storing a column in fewer bytes | each column apart in a column store; no more pages, fewer once the saving reaches a page's bytes; it can also grow a column |
| **Dictionary encoding** | a column of repeated values | the $d$ values' bytes plus $n$ codes, 1 byte for $d\le256$, 2 for $d\le65{,}536$; smaller only if values repeat and are longer than a code |
| **Run-length encoding, runs** | equal values one after another | a value and how many rows in a row hold it; between $d$ and $n$ runs, set by the order of the rows |
| **Vectorized execution** | each step of a query | calls: $n$ a row at a time, $\lceil{n/v}\rceil$ with vectors of $v$ (DuckDB: 2,048); the same pages read |
| **Measurement, control** | a claim about size or speed | the other layout or method, same input, same answer; a time taken several times, the best kept, a fact of that machine, data and code |

## Key points

- A row store keeps each row's values together, whole rows in a page; a column store keeps each column's values together. A question that reads a few columns of every row reads only their pages in a column store: on a large table, about those columns' share of the row store's pages (a small table can cost as many or more). One whole row, read once its page is known or added, touches one page of a row store, and a page of each column of a column store.
- A dictionary stores each distinct value of a column once and a short code for each row; it makes the column smaller only when the values repeat and are longer than a code. Runs store a value and how many rows in a row hold it; the order of the rows decides how many runs there are.
- Vectorized execution calls each step of a query once for each vector of a column's values (DuckDB: 2,048) instead of once for each row; it changes the work per value, not the pages read. A measurement of it is a fact of its machine, its data and its code.
- Choose the store by the workload: a row store for transactional work (PostgreSQL), a column store for analytical work (DuckDB). Count the pages and measure on the data, beside a control, before you believe a claim.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Pages:** PostgreSQL 16's Database Page Layout, what an 8,192-byte page holds besides its rows.
- **Vectors:** DuckDB 1.3's Execution Format, the vectors of part 3 and how DuckDB stores their values.
- **Compression:** Lightweight Compression in DuckDB, dictionaries, runs, bit packing and FSST, with DuckDB's choice per column.
- **Research:** Abadi, Madden, Hachem, Column-Stores vs. Row-Stores: How Different Are They Really? (SIGMOD 2008), the two designs measured side by side on analytical questions.

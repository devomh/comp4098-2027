# Lesson 10: DuckDB on Files: CSV and Parquet Queried in Place, Compared with PostgreSQL

## Learning objectives

By the end of this lesson you will be able to:

- **Query** files where they lie with DuckDB, from Python: (a) a CSV file, and the types DuckDB guesses for it; (b) a result passed on, to a pandas DataFrame or to a file, as when a CSV file is converted to Parquet. *(Apply)*
- **Count** what a question reads from a Parquet file, using its footer: (a) the chunks of the columns the question names, and their bytes; (b) the row groups its filter cannot skip, from each chunk's minimum and maximum. *(Apply)*
- **Compare** two ways to reach the same rows: (a) DuckDB inside your program against PostgreSQL's server: where the query runs, which programs may write at once, and what each needs and checks before the first answer; (b) a CSV file against a Parquet file, by the bytes a question reads, measured beside a control. *(Analyze)*
- **Choose** an engine and a file for a job: DuckDB or PostgreSQL, CSV or Parquet, and the order of a Parquet file's rows, from who writes, who reads and what the questions filter on; and name what the choice costs. *(Evaluate)*

> **Where this sits:** the second lesson of Module 2. Lesson 9 laid a table out as rows and as columns; this lesson queries files with DuckDB, called from Python, and compares it with PostgreSQL's server. Lesson 16 runs the same queries on both engines.

> **Practice:** Lab --- DuckDB on files · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters, sections 1 to 4, and the lab's Setup and Steps 1 to 3. The lab's Steps 4 and 5, its two exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

Lesson 9 laid the earthquakes out as rows and as columns and counted the pages a question reads; this lesson puts the columns in a file, a Parquet file, and lets DuckDB query it, and the CSV file it came from, where they lie.

## Why this matters

**One call, no server.** Lesson 7 needed five things before PostgreSQL could answer one question about a CSV file:

1.  the server installed and started;
2.  a password;
3.  each table created, with its types and constraints;
4.  the file copied to `/tmp`, where the server can read it;
5.  `COPY`, in its `load`.

Lesson 1's table sent the busiest days of the year to DuckDB. Here DuckDB, imported into the notebook, answers from the earthquakes' CSV file, `/tmp/quakes/quakes.csv`, in one call: 2020-01-07, with 207 earthquakes, 2020-01-11 with 170, 2020-01-06 with 134. No server, no password, no table created first.

Then the same rows go into a Parquet file: 173,970 bytes against the CSV file's 677,358 bytes. To find the average magnitude, DuckDB reads 1,355 kB of the CSV file and 25 kB of the Parquet file (a kB is 1,000 bytes). The same rows, the same answer, and about one fiftieth of the bytes.

Three questions for this lesson: **why so little, what does the file give up for it, and when is the server still the tool?** How a file is laid out decides what a question reads.

## 1. DuckDB inside your program

### A database inside your program

PostgreSQL is a **server**: a program of its own, which many clients use at once, each through its session (Lesson 8). DuckDB is an **in-process database**: a library that runs inside the program that calls it. Imported into a Python notebook, it answers there, with no server to install, start or log in to. Its database lives in that program's memory, or in one file.

|  | PostgreSQL (Lessons 7 and 8) | DuckDB (this lesson) |
|----|----|----|
| What runs the query | a server, a program of its own | the notebook's own process |
| What is installed | the server (Lesson 7's `apt-get`) | nothing on Colab |
| Logging in | a user and a password | none |
| Where the data is | the server's tables | the program's memory, one database file, or files read in place |
| Who writes at once | many sessions (Lesson 8's two) | one program |

The last row is the price of having no server. Step 5 of the lab opens a database file in the notebook, then runs a second program, `SECOND`, that tries to open the same file:

``` python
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

``` text
while this notebook has it open, a second program: refused
    (Could not set lock on file)
and one that asks only to read: refused
    (Could not set lock on file)
after db.close(), a second program: opened it, 7088 rows
```

While the notebook has the file open to write, the second program is refused, and so is one that asks only to read. Once the notebook closes it, the second program opens it and counts its 7,088 rows. PostgreSQL, in Lesson 8, had two sessions open on the same database at once, each under its rules.

**One program at a time writes a DuckDB database file**

While a program has the file open to write, a second program is refused it, even to read. Inside that one program, DuckDB serves several connections (its documentation's "Concurrency", below in Where to go deeper); many programs writing at once is a server's work.

### SQL from Python

Lessons 1 to 8 ran SQL in `%%sql` cells. Such a cell showed only its last result, at most 10 rows, as a table on the screen, and the program could not keep it. Lesson 9 timed Python functions and wrote files, and from Lesson 9 on the labs call SQL from Python: a result goes on to pandas, a timer or a file.

`duckdb.sql("...")` returns a result that the program keeps using:

| Call on the result | What the program gets | In this lesson |
|----|----|----|
| `.df()` | a pandas DataFrame | the busiest days (section 2) |
| `.fetchall()` | a list of tuples, one a row | the guessed types (section 2), the footer (section 3) |
| `.fetchone()` | one tuple, the first row | the averages (section 3) |

And `COPY (query) TO 'file' (FORMAT parquet)`, run by `duckdb.sql`, writes the query's result to a file: the CSV file becomes a Parquet file in section 3.

`duckdb.sql` works in a database in memory that DuckDB keeps for the program; `duckdb.connect(path)` opens a database file, as Lesson 9 did and as Step 5 does above, and its `.sql()` returns the same kind of result. A pandas DataFrame is queried by its variable's name:

``` python
duckdb.sql("SELECT count(*) FROM quakes").fetchone()
```

reads the Setup's DataFrame `quakes` and returns `(7088,)`, its rows.

A DuckDB result printed as it is draws its table with box-drawing characters, which are not ASCII; the labs turn a result into a DataFrame with `.df()`, or into tuples, before they print it.

## 2. A CSV file, queried in place

### A file, queried where it lies

DuckDB **queries a file in place**, where it lies: the query names the file, and DuckDB reads it at each query. Lesson 1's question, the busiest days, asked of the CSV file:

``` sql
SELECT day, count(*) AS quakes
FROM '/tmp/quakes/quakes.csv'
GROUP BY day
ORDER BY quakes DESC
LIMIT 3
```

Clause by clause, it is Module 1's SQL, with one change: in `FROM`, the file's path, in quotes, stands where a table's name would be. Nothing was created and nothing loaded before it; the answer, three days, is in the next part.

Lesson 7's `load` went another way: `CREATE TABLE` first, with each column's type and the table's constraints; the file copied to `/tmp` for the server; then `COPY`, which checked each row once, as it entered the table.

What querying in place gives up is that check. DuckDB checks no key and no constraint on a file: the rows are whatever the file holds. A line written twice in the file is two rows in every answer, and the file can change between two queries. A table that declares its key, in DuckDB too (Lesson 2 created such tables), refuses the second line: the rule belongs to the table, not to the engine.

### A CSV has no types

A **CSV file** (comma-separated values) holds only text, a line a row, its values separated by commas, with no type stored. DuckDB **guesses** each column's type from the text; its documentation calls the part that guesses the "sniffer". `DESCRIBE` shows the guess. Step 1 of the lab asks for it, and then for the busiest days, as a DataFrame:

``` python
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

``` text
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
```

From the text alone, DuckDB made `time` a timestamp, `day` a date, `mag` and `depth_km` numbers, and the other four columns text. The busiest days come back as a pandas DataFrame, numbered from 0.

Another reader may guess otherwise. Two towns and their postal codes, as a CSV file:

``` csv
town,zip
Yauco,00698
Ponce,00716
```

| Reader             | Type of `zip` | Yauco's `zip` |
|--------------------|---------------|---------------|
| DuckDB             | `VARCHAR`     | `00698`       |
| pandas' `read_csv` | `int64`       | `698`         |

A code is not a number: pandas read Yauco's `00698` as the number 698. What pandas makes of the earthquakes' file is the question of Step 1 of the lab, not answered here.

A CSV file has a cost, too. Nothing marks where a column lies in it but the commas, so to read one column of every row, DuckDB reads every byte of the file. Section 3 measures it, and finds the file read twice: once to guess the types, once to answer. With the guessing off (the columns and their types given to `read_csv`, in Step 4 of the lab), the average magnitude reads 677 kB, the file once.

## 3. Parquet: a table by columns, in a file

### Row groups, chunks and a footer

**Parquet** is a file format that stores a table by columns. Its rows are cut into **row groups**; inside a group, each column's values form a **column chunk**, compressed apart, as Lesson 9 compressed a column. **The footer**, at the file's end, records the columns' types and, for every chunk, where it starts, its bytes and, as DuckDB writes them, the **minimum and maximum** of its values; Parquet calls these "statistics".

Lesson 9's eight earthquakes of January 7, 2020, with four columns, `id`, `time`, `mag` and `net`, in order of time, are a CSV file of nine lines, a header and a line a row:

``` csv
id,time,mag,net
pr2020007062,04:19:03,2.60,pr
pr2020007059,04:21:00,2.61,pr
pr2020007007,04:24:27,6.40,pr
us70006vmc,04:29:49,5.00,us
us60007c6s,04:30:55,4.60,us
us70006vm9,04:34:01,5.60,us
us60007c6f,04:40:53,3.70,us
usa0006blz,04:47:33,2.90,us
```

As a Parquet file in row groups of 3 rows (a model: DuckDB itself rounds the rows a group up to a multiple of 2,048), the toy has 8 rows, 4 columns, 3 rows a group, so 3 groups and 12 chunks, 4 a group; the last group holds the 2 rows left.

| Row group | `id`         | `time`   | `mag` | `net` |
|-----------|--------------|----------|-------|-------|
| 1         | pr2020007062 | 04:19:03 | 2.60  | pr    |
| 1         | pr2020007059 | 04:21:00 | 2.61  | pr    |
| 1         | pr2020007007 | 04:24:27 | 6.40  | pr    |
| 2         | us70006vmc   | 04:29:49 | 5.00  | us    |
| 2         | us60007c6s   | 04:30:55 | 4.60  | us    |
| 2         | us70006vm9   | 04:34:01 | 5.60  | us    |
| 3         | us60007c6f   | 04:40:53 | 3.70  | us    |
| 3         | usa0006blz   | 04:47:33 | 2.90  | us    |

*Figure: The eight earthquakes as a Parquet file: three row groups of column chunks, then the footer.*

Read @fig-parquet from the top. Each group keeps its rows together, as a row store keeps a row; inside the group, each column's values are apart, as in a column store: Lesson 9's two layouts, mixed. The two chunks with a thick border, `mag` in groups 1 and 2, are the chunks that the question "how many of magnitude 5 or more" reads; the next part traces why. The footer, at the bottom, is all a reader needs to know what lies where. Its minimum and maximum for each chunk, in full:

| Group | Column | Minimum      | Maximum      |
|-------|--------|--------------|--------------|
| 1     | `id`   | pr2020007007 | pr2020007062 |
| 1     | `time` | 04:19:03     | 04:24:27     |
| 1     | `mag`  | 2.60         | 6.40         |
| 1     | `net`  | pr           | pr           |
| 2     | `id`   | us60007c6s   | us70006vmc   |
| 2     | `time` | 04:29:49     | 04:34:01     |
| 2     | `mag`  | 4.60         | 5.60         |
| 2     | `net`  | us           | us           |
| 3     | `id`   | us60007c6f   | usa0006blz   |
| 3     | `time` | 04:40:53     | 04:47:33     |
| 3     | `mag`  | 2.90         | 3.70         |
| 3     | `net`  | us           | us           |

The minimum and maximum of a text column are the first and last in alphabetical order: group 1's `id` runs from pr2020007007 to pr2020007062, though pr2020007062 is its first row.

Step 2 of the lab writes the real earthquakes as a Parquet file, in row groups of 2,048 rows, and compares the types:

``` python
duckdb.sql("""
    COPY (SELECT * FROM '/tmp/quakes/quakes.csv')
    TO '/tmp/quakes/quakes.parquet' (FORMAT parquet, ROW_GROUP_SIZE 2048)""")
for name in ("quakes.csv", "quakes.parquet"):
    print(f"{name:15} {(FOLDER / name).stat().st_size:8,} bytes")
stored = duckdb.sql("DESCRIBE SELECT * FROM '/tmp/quakes/quakes.parquet'").fetchall()
print("types stored in the file, the same as guessed:",
      [c[:2] for c in stored] == [c[:2] for c in guessed])
```

``` text
quakes.csv       677,358 bytes
quakes.parquet   173,970 bytes
types stored in the file, the same as guessed: True
```

The Parquet file holds the same rows in about a quarter of the CSV file's bytes, and it stores the types: `DESCRIBE` reads them from the footer, the same types DuckDB guessed for the CSV file. A reader of the Parquet file no longer guesses. Inside each chunk, the values are compressed, as Lesson 9 compressed a column.

### What a question reads

A question on a Parquet file reads the footer first. Then it reads chunks only: those of the columns it names, its filter's column included, and only in the row groups whose minimum and maximum can hold a value its filter asks for, when the filter compares a column with a constant. A group whose range rules those values out is skipped, unread. DuckDB's documentation calls the first saving **projection pushdown** (only the columns named) and the second **filter pushdown** (only the groups the filter cannot rule out).

The toy's four questions, each traced on the footer:

| Question | Columns it names | Groups read | Chunks read, of 12 | Rows it uses |
|----|----|----|----|----|
| The average magnitude | `mag` | 1 to 3 | 3 | 8 |
| How many of magnitude 5 or more | `mag` | 1 and 2 | 2 | 3 |
| Everything about pr2020007007 | all four | 1 | 4 | 1 |
| The time and magnitude of each earthquake of net us | `time`, `mag`, `net` | 2 and 3 | 6 | 5 |

- **The average magnitude** has no filter: `mag`'s chunk in every group, 3 chunks.
- **Magnitude 5 or more:** group 3's `mag` runs from 2.90 to 3.70, below 5, so group 3 is skipped. Groups 1 and 2 have a maximum of 5 or more and are read: 2 chunks, for 3 rows (6.40, 5.00 and 5.60). They are the two thick borders of @fig-parquet.
- **Everything about pr2020007007:** only group 1's `id` range, pr2020007007 to pr2020007062, holds it; groups 2 and 3 start with `us`. One group, all four of its chunks.
- **The earthquakes of net us:** group 1's `net` runs from pr to pr, so it is skipped; groups 2 and 3 are read, three columns each, 6 chunks, for 5 rows.

The CSV file, for each of the four: all of it, every time.

In general, with $n$ rows, $c$ columns and $r$ rows a group, a Parquet file has $g$ groups, $n/r$ rounded up, and $g \cdot c$ chunks. A question that names $k$ columns, its filter's included, and whose filter (a column compared with a constant) $g'$ groups' minimum and maximum can hold, reads the footer and at most $k \cdot g'$ chunks; with no filter, $g' = g$:

$$
g = \left\lceil \frac{n}{r} \right\rceil, \qquad \text{chunks} = g \cdot c, \qquad \text{chunks read} \le k \cdot g'.
$$

The toy has $n = 8$, $r = 3$, $c = 4$, and the question on net us names $k = 3$ columns with $g' = 2$:

$$
\begin{aligned}
g &= \left\lceil \frac{8}{3} \right\rceil = 3\\[6pt]
g \cdot c &= 3 \cdot 4 = 12\\[6pt]
k \cdot g' &= 3 \cdot 2 = 6
\end{aligned}
$$

DuckDB rounds $r$, its `ROW_GROUP_SIZE` (122,880 rows unless the `COPY` says otherwise), up to a multiple of 2,048; the last group, or a small file's only group, holds the rest.

**The order of the rows decides what a filter skips.** The question on net us skips group 1 because the toy, in order of time, happens to hold its `pr` events first. `mag` is mixed in every group, so a filter on it skips little: here only group 3, whose largest magnitude is below 5.

The real file's footer is printed by Step 3 of the lab, with `parquet_metadata`. DuckDB numbers the groups from 0, not from 1 as the toy does; and the file's rows, like the CSV file's, run from the newest earthquake to the oldest, so group 0 holds the newest:

``` python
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

``` text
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
```

The formula on the real file: $n = 7{,}088$ rows, $r = 2{,}048$, $c = 8$ columns.

$$
\begin{aligned}
g &= \left\lceil \frac{7088}{2048} \right\rceil = 4\\[6pt]
g \cdot c &= 4 \cdot 8 = 32\\[6pt]
7088 - 3 \cdot 2048 &= 944
\end{aligned}
$$

Four groups, 32 chunks, and the last group holds the 944 rows left. The average magnitude on January 7 names `day` and `mag`, $k = 2$. Only group 3's `day` range, 2019-12-28 to 2020-01-10, can hold January 7, so $g' = 1$: the footer and at most $2 \cdot 1 = 2$ chunks.

A range that holds a value does not promise a row with it: the footer only rules groups out. Group 3 is read because January 7 lies in its range; whether a row has that day is known only once its chunk is read.

### Measured: the bytes a question reads

The counts say what a question may need. A measurement says what this program read. Step 4 of the lab asks the same three questions of both files, counts the bytes the program reads from files while DuckDB answers, as Linux counts them, and checks that both files give the same averages, the control:

``` python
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

``` text
kB read                     CSV  Parquet
every column              1,355      184
the average magnitude     1,355       25
the same, on January 7    1,355        9
the same averages from both files, rounded: True
```

Row by row:

- **The CSV file:** 1,355 kB for every question, twice the file's 677 kB. DuckDB read every byte once to guess the types, then again to answer, whatever the question named.
- **Every column, from the Parquet file:** 184 kB, about the whole file (174 kB) and a little more.
- **The average magnitude:** 25 kB, about `mag`'s four chunks (18,155 bytes, 18 kB) and what every question reads first: 6 kB, read by a question that names no column, `count(*)`.
- **On January 7:** 9 kB, what every question reads first and two chunks of group 3, its `day` and its `mag`.

The control holds: both files give the same averages, so the bytes saved were not answers lost. What this measurement does not show: a time, PostgreSQL, a file of millions of rows, or another version of DuckDB.

## 4. Which engine, which file

Choose by who writes and who reads. Many programs changing the same data at once, under its rules (transactional work): PostgreSQL. One program's questions over many rows, on files or in its own database file (analytical work): DuckDB. A CSV file to hand data to people and to any tool; a Parquet file to keep a table for analysis, in the order its filters need.

Lesson 1's table, as Lesson 9 left it, with one row added:

| The job | Workload | What it cannot afford | System | What the other choice would cost |
|----|----|----|----|----|
| Record each earthquake and correct it | transactional | a change lost or half made | PostgreSQL, module 1 | a column store: a page of each column for each row added or read |
| Find the busiest days of a year | analytical | an answer from incomplete data | DuckDB, this lab and module 2 | a row store: reading every column to use one |
| Enroll a student in a course section | transactional | the same seat given twice | PostgreSQL, module 1 | a column store: a page of each column for the row added |
| Average magnitude by month of a year's earthquakes | analytical | an answer from incomplete data | DuckDB, a column store | a row store: reading every column to use two |
| Keep a year's earthquakes for questions about one day | analytical | an answer from incomplete data | DuckDB, on a Parquet file in order of time | a CSV: every byte read for every question |

**What each choice costs.**

- **DuckDB:** one program at a time writes its database file (section 1).
- **A file queried in place:** no rule is checked; the rows are what the file holds (section 2).
- **Parquet:** a person cannot read it; it is written whole, by `COPY`, and never changed in place. DuckDB refuses an `UPDATE` of it: `UPDATE '/tmp/quakes/quakes.parquet' SET mag = 0` fails with "Binder Error: Can only update base table!". So a Parquet copy is as old as its last `COPY`, like Lesson 6's star, rebuilt from the tables that change.
- **An order of the rows:** it serves one filter and not another.

The last cost, worked. `quakes.parquet` is in order of time, and each of its groups holds both nets. The same rows written in order of net, then time:

``` sql
COPY (SELECT * FROM '/tmp/quakes/quakes.csv' ORDER BY net, time)
TO '/tmp/quakes/by_net.parquet' (FORMAT parquet, ROW_GROUP_SIZE 2048)
```

keep each net's rows together. The `net` minimum and maximum of each group, in both footers:

| Group | `quakes.parquet`, in order of time | `by_net.parquet`, in order of net, then time |
|----|----|----|
| 0 | pr to us | pr to pr |
| 1 | pr to us | pr to pr |
| 2 | pr to us | pr to pr |
| 3 | pr to us | pr to us |

The groups each footer leaves in:

| Question                     | In order of time | In order of net, then time |
|------------------------------|------------------|----------------------------|
| The earthquakes of net us    | 4                | 1                          |
| The earthquakes of January 7 | 1                | 2                          |

Each order serves one filter: keep the order of the filter asked most. Time as the second key matters, too: in `by_net.parquet`, January 7 lies in 2 groups, one for each net, where `ORDER BY net` alone, which leaves a net's rows in no set order, leaves it in all 4. Exercise 1 of the lab tries an order by `mag`.

## To read later

Four more things, none needed in class or by the exercises.

1.  **Many files in one query.** A folder made with `(FOLDER / "halves").mkdir(exist_ok=True)` gets the year's two halves, its only files:

    ``` sql
    COPY (SELECT * FROM '/tmp/quakes/quakes.parquet'
          WHERE day < DATE '2020-07-01')
    TO '/tmp/quakes/halves/before_july.parquet' (FORMAT parquet)
    ```

    and the same with `day >= DATE '2020-07-01'`, to `from_july.parquet`. Then a pattern in place of a file's name,

    ``` sql
    FROM '/tmp/quakes/halves/*.parquet'
    ```

    reads every file it matches as one table: 5,297 rows in the first file, 1,791 in the second, 7,088 in both.

2.  **Other sources.** DuckDB also reads PostgreSQL's tables, through its `postgres` extension, and JSON files (Lesson 18).

3.  **DuckDB's own database file is not a Parquet file.** The file of Step 5, like Lesson 9's, has its own format, with the compression Lesson 9 printed. This call asks it for a Parquet footer:

    ``` python
    duckdb.sql("SELECT * FROM parquet_metadata('/tmp/quakes/quakes.duckdb')")
    ```

    It fails with "Invalid Input Error: No magic bytes found at end of file '/tmp/quakes/quakes.duckdb'".

4.  **Other writers.** Other programs write Parquet too (pandas, through `pyarrow`), with their own group sizes. DuckDB rounds the rows a group up to a multiple of 2,048 rows, the size of its vectors (Lesson 9).

## Common errors

1.  **"A question on one column of a CSV file reads that column."** It reads every byte: 1,355 kB of the CSV file for the average magnitude, the same as for every column (section 3).
2.  **"The types are in the CSV file."** They are guessed, and another reader guesses otherwise: the two towns' `zip` is `VARCHAR` with the value `00698` for DuckDB, `int64` with the value 698 for pandas.
3.  **"The footer's range holds the value, so a row has it."** A range is a bound. The toy's group 1 has a `mag` range of 2.60 to 6.40, which holds 5.00, and none of its rows has magnitude 5.00. The footer can only rule a group out.
4.  **"Correct the Parquet file with `UPDATE`."** DuckDB refuses it. Write the file again, or keep the data where it changes, in a database.

## A frequent question

**Why not pandas' `read_csv`?** Called as in Step 1 of the lab, pandas' `read_csv` reads the whole CSV file into memory, every column, with its own guesses (the two towns' `zip`). DuckDB answers on the file, or on a Parquet copy, reading only chunks, and hands pandas the result with `.df()`. Both run in the program; neither is a server. Use pandas on what fits and is small; DuckDB to ask SQL of files, and of DataFrames by name.

## Exercises

- In the lab, after its five steps, you have two tasks: *which order to write* (Exercise 1 of the lab), where you choose the order of a Parquet file's rows, and *one group or four* (Exercise 2 of the lab), where you measure what one large group costs.
- In the exercises with solutions, on the university's files, all to do by hand:
  - *Files in place* (Exercises 1 and 2): what DuckDB guesses, and from a file to a file.
  - *Inside a Parquet file* (Exercise 3 of the exercise page): reading a footer.
  - *Two engines, two files* (Exercises 4 and 5): two engines on the same files, and a measurement on the enrollments.
  - *Choosing* (Exercises 6 and 7): true or false, and weather stations.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **In-process database** | no server to install, start or log in to | a library inside the program that calls it; its database in memory or in one file, which one program at a time opens to write |
| **Querying a file in place** | a question on a file | `FROM 'quakes.csv'`, read at each query; nothing created or loaded, no key or constraint checked |
| **CSV file, type detection** | handing data to people and any tool | text only; DuckDB guesses each type (`DESCRIBE`), another reader may guess otherwise; every byte read |
| **Parquet: row group, column chunk, footer** | keeping a table for analysis | rows cut into groups, each column of a group a compressed chunk; the footer: types, each chunk's start, bytes, minimum and maximum |
| **What a question reads** | counting before measuring | the footer, then at most $k\cdot g'$ chunks of $g\cdot c$, $g=\lceil n/r\rceil$; the bytes read, measured |
| **SQL from Python** | passing a result on | `COPY (query) TO 'file' (FORMAT parquet)` to a file; `.df()`, `.fetchall()`; a DataFrame by its name |
| **Choosing an engine and a file** | who writes, who reads | PostgreSQL: many writers under rules; DuckDB: one program's analysis; CSV to share, Parquet to analyze, in its filters' order |

## Key points

- DuckDB queries a CSV file where it lies, `SELECT ... FROM 'file.csv'`, in a Python call. The file stores no types: DuckDB guesses them (`DESCRIBE` shows the guess), and another reader may guess otherwise. A result goes on to pandas (`.df()`) or to a file (`COPY ... TO`).
- A Parquet file stores a table by columns, in row groups, and its footer gives each chunk's bytes, minimum and maximum, as DuckDB writes them. A question reads at most the chunks of the columns it names, in the groups whose range can hold the values its filter asks for: the order of the rows can change how many groups a filter can skip.
- DuckDB runs inside your program: no server, and while one program has its database file open to write, no other program may open it. PostgreSQL is a server that many sessions use at once, and loads a file into a table whose rules it checks.
- Choose by who writes and who reads: PostgreSQL for many writers under rules, DuckDB for one program's analysis; a CSV to share with people and any tool, Parquet to analyze, written whole and kept in the order its filters need. Measure the bytes before you believe a file is cheaper.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **One program at a time:** DuckDB 1.3's Concurrency, which programs and connections may read and write a database file.
- **The guess:** DuckDB 1.3's CSV Auto Detection, how DuckDB decides each column's type, and how to give the types yourself.
- **Parquet in DuckDB:** DuckDB 1.3's Reading and Writing Parquet Files, the options of `COPY ... TO` and the pushdowns of section 3.
- **The format itself:** Apache Parquet's File Format, row groups, column chunks and the footer, with a diagram of the file.

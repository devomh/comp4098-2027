---
title: "Lab: Redis Concepts and Practice: Keys, Values and a Cache in Front of the Database"
unit: "IV"
lesson: 21
type: lab
runtime: colab
tags: [Redis, redis-py, key, expiry, hash, set, sorted set, cache, hit, miss]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Redis Concepts and Practice: Keys, Values and a Cache in Front of the Database

**Goal:** keep values under keys in Redis and read them back by the key, from Python; then put Redis in front of
the university's database as a cache, count its hits and misses, time them against the database alone, and see
what a cached answer shows after a write. This lab goes with the concept page
[Redis Concepts and Practice: Keys, Values and a Cache in Front of the Database](l21_concept_redis_cache.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs Redis, starts its server and reads the university's tables into DuckDB; Step 1 stores values under keys, Step 2 tries a hash, sets and a sorted set, Step 3 puts a cache in front of DuckDB, Step 4 times it, and Step 5 enrolls a student in a section that has one seat left; the two exercises of *Your Turn* build caches of your own, then choose a policy for an enrollment week. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u04_data_access/l21_lab_redis_cache.ipynb)

**Start here:** run the Setup first, at the start of class: it installs Redis, starts the server and reads the
university's files in about 30 seconds. The server ends with the Colab session; to start over, run the Setup again.
Steps 1 and 2 put keys on the server, and Step 3 empties it before its cache starts. Step 5's enrollments stay in
DuckDB until the given cell of Exercise 2 reloads the table, or the Setup runs again.

## Setup

Redis is installed from Ubuntu's package and started as one server on this Colab runtime, on port 6379. It is
started to keep nothing on disk (`--save ""`, `--appendonly no`) and with no memory limit, so it drops no key while
the lab runs. A Redis server started with no options does write snapshots of its keys to disk; this one is set up
for a notebook that throws its data away. The program reaches the server through a client, redis-py: `r` in the
cells below.

The university's four tables from Lesson 2 (`courses`, `sections`, `students`, `enrollments`) are read into DuckDB:
that is the database the cache stands in front of, and `con` is its connection. `duckdb.connect()` keeps its tables
in memory too. Two functions are the database's: `seats_left(section)` is its answer, the capacity minus the
enrollments, and `enroll(student, section)` is its write, which adds a row only while a seat is left, Lesson 8's rule
in one `INSERT`. A `?` in the SQL stands for a value of the list after it, in order.

```python
!apt-get update -qq > /dev/null 2>&1
!apt-get install -y -qq redis-server > /dev/null 2>&1
%pip install -q redis==8.2.1
```

```python
import subprocess
import time
from pathlib import Path

import duckdb
import numpy as np
import redis
import requests

subprocess.run(["pkill", "-x", "redis-server"])    # Setup run again: start over
time.sleep(1)
server = subprocess.Popen(
    ["redis-server", "--port", "6379", "--save", "", "--appendonly", "no"],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)   # nothing on disk
time.sleep(1)
r = redis.Redis(host="localhost", port=6379, decode_responses=True)
print("Redis", r.info()["redis_version"], "answers:", r.ping())
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Redis 7.0.15 answers: True
~~~
</details>

The server runs Redis 7.0.15 and answers the client's `ping`.
<!-- #endregion -->

```python
FOLDER = Path("../u01_relational/data/university")   # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/university"
con = duckdb.connect()                               # the database of record
for name in ["courses", "sections", "students", "enrollments"]:
    path = FOLDER / f"{name}.csv"
    if not path.exists():
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path = Path(f"/tmp/{name}.csv")
        path.write_bytes(reply.content)
    con.read_csv(str(path)).create(name)

def seats_left(section):
    """The database's answer: the capacity minus the enrollments."""
    return con.execute("""
        SELECT s.capacity - count(e.student_id)
        FROM sections AS s
        LEFT JOIN enrollments AS e ON e.section_id = s.section_id
        WHERE s.section_id = ?
        GROUP BY s.capacity""", [section]).fetchone()[0]

def enroll(student, section):
    """The database decides: a new row only while a seat is left."""
    added = con.execute("""
        INSERT INTO enrollments (student_id, section_id, enrolled_on)
        SELECT ?, ?, DATE '2026-08-01'
        WHERE (SELECT capacity FROM sections WHERE section_id = ?)
              > (SELECT count(*) FROM enrollments WHERE section_id = ?)
          AND NOT EXISTS (SELECT 1 FROM enrollments
                          WHERE student_id = ? AND section_id = ?)""",
        [student, section, section, section, student, section])
    return added.fetchone()[0] == 1

sections = [row[0] for row in con.sql("""
    SELECT section_id FROM sections
    WHERE term = '2026-08' ORDER BY section_id""").fetchall()]
print(len(sections), "sections in 2026-08; seats left in 74:", seats_left(74))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
30 sections in 2026-08; seats left in 74: 1
~~~
</details>

The term 2026-08 has 30 sections, and `sections` lists their ids in order. Section 74, of COMP3201, has one seat
left: Lesson 8's last seat, which Step 5 comes back to.
<!-- #endregion -->

## Step 1: Keys and values

A key is text, named by convention `kind:id:field`: `section:74:seats` is the seats left in section 74. The cell
stores the database's answer for section 74 under that key and reads it back, counts two page views with `incr`,
gives the key an expiry of 2 seconds and waits 3, then sets it with `ex=60` and once more with a plain `set`. `ttl`
returns the seconds a key has left.

**(a)** Before you run the cell, write in a text cell: the type of what `r.get` returns, and the number the last line
prints.

```python
key = "section:74:seats"                           # kind:id:field
r.set(key, seats_left(74))
value = r.get(key)
print(key, "holds", repr(value), "of type", type(value).__name__)
print("views:", r.incr("section:74:views"), r.incr("section:74:views"))
r.set(key, seats_left(74), ex=2)                   # an expiry: 2 seconds
print("ttl:", r.ttl(key))
time.sleep(3)
print("3 s later:", r.get(key), r.ttl(key))
r.set(key, seats_left(74), ex=60)
r.set(key, seats_left(74))                         # set again, no ex
print("ttl after a plain set:", r.ttl(key))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
section:74:seats holds '1' of type str
views: 1 2
ttl: 2
3 s later: None -2
ttl after a plain set: -1
~~~
</details>

**(a)** `r.get` returned `'1'`, a `str`, though `seats_left(74)` gave the number 1: Redis keeps the value as text, and
this lab's client (`decode_responses=True`) hands it back as text. The counter printed 1, then 2: `incr` counted the
missing key `section:74:views` as 0 and returned the new number each time. The key with `ex=2` had 2 seconds left;
3 seconds later `get` gave `None` and `ttl` gave -2, a key that is not there. The last line is -1, a key with no
expiry: the plain `set` after `ex=60` removed the expiry, and the key now stays until it is deleted.
<!-- #endregion -->

### Your part: section 73, a number

**(b)** In a new cell, store section 73's seats left under its key, then take 1 from it with `r.decr`, and print
the result beside `seats_left(73)`. Complete the marked line and uncomment the cell.

**(c)** In the same cell, complete the expression that adds 1 to section 74's stored value, as a number.

```python
# r.set("section:73:seats", ____)                  # <- complete
# print("after decr:", r.decr("section:73:seats"), " database:", seats_left(73))
# print("74's value plus 1:", ____)                # <- complete
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
r.set("section:73:seats", seats_left(73))
print("after decr:", r.decr("section:73:seats"), " database:", seats_left(73))
print("74's value plus 1:", int(r.get("section:74:seats")) + 1)
~~~

~~~text
after decr: -1  database: 0
74's value plus 1: 2
~~~

**(b)** Section 73 had no seat left, and `decr` took its key to -1 without a complaint: Redis checks no rule on a
value. The database still holds 0, since nothing was written to it.

**(c)** `int(r.get("section:74:seats")) + 1`. The reply is the text `'1'`; `int(...)` turns it into a number before
the arithmetic.
</details>
<!-- #endregion -->

## Step 2: A hash, sets and a sorted set

A value can have a structure. The cell keeps section 74 as a hash, one field for the course and one for the
capacity; each student's 2026-08 sections as a set, `student:{id}:sections`; and the count of each section's
enrollments as a sorted set, `term:2026-08:enrolled`, whose score is the count. The cell fills the sets and the
sorted set from the 2026-08 rows of `enrollments`. The sorted set is deleted first, so a second run of the cell counts from 0 again. Then it asks which
sections students 1084 and 1244 share, and lists the five most enrolled sections. Sections 66, 76 and 89 have 18
enrollments each.

**(a)** Before you run the cell, write in a text cell: the type of `capacity` in what `hgetall` returns, and the
order in which the last line lists sections 66, 76 and 89.

```python
course, capacity = con.execute(
    "SELECT course_code, capacity FROM sections WHERE section_id = 74").fetchone()
r.hset("section:74", mapping={"course": course, "capacity": capacity})
print(r.hgetall("section:74"))
rows = con.sql("""
    SELECT e.student_id, e.section_id
    FROM enrollments AS e
    JOIN sections AS s ON s.section_id = e.section_id
    WHERE s.term = '2026-08'""").fetchall()
r.delete("term:2026-08:enrolled")                  # run again: counts from 0
for student, section in rows:
    r.sadd(f"student:{student}:sections", section)
    r.zincrby("term:2026-08:enrolled", 1, section)
print("1084:", sorted(r.smembers("student:1084:sections")))
print("1244:", sorted(r.smembers("student:1244:sections")))
print("both:", sorted(r.sinter("student:1084:sections", "student:1244:sections")))
top = r.zrange("term:2026-08:enrolled", 0, 4, desc=True, withscores=True)
print("most enrolled:", top)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
{'course': 'COMP3201', 'capacity': '13'}
1084: ['64', '72', '87']
1244: ['64', '72', '73']
both: ['64', '72']
most enrolled: [('64', 22.0), ('79', 19.0), ('89', 18.0), ('76', 18.0), ('66', 18.0)]
~~~
</details>

**(a)** The capacity came back as `'13'`, text: a hash returns every value as text, as a plain key does. The last
line lists the tied sections as 89, 76, 66. Members with the same score are ordered by their text, and `desc=True`
reverses that order too, so the three sections at 18 come out in reverse order of their text.

The sets answer by key: `sinter` gave the two sections, 64 and 72, that students 1084 and 1244 share, without a
join. The section ids come back as text, `'64'`: a set holds its members as text.
<!-- #endregion -->

### Your part: one student, the fewest, the full sections

**(b)** In a new cell, print student 1036's sections, sorted, and whether 1036 is in section 74; then the three
sections with the fewest enrollments.

**(c)** Keep a set `term:2026-08:full` of the sections with no seat left, found with `seats_left`. In the text
cell, write what must also change when a student takes a section's last seat.

```python
# print("1036:", sorted(____), " in 74:", ____)    # <- complete
# print("fewest:", r.zrange("term:2026-08:enrolled", ____, withscores=True))
# for section in sections:
#     if seats_left(section) == 0:
#         ____                                     # <- complete
# print("full:", sorted(r.smembers("term:2026-08:full")))
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
print("1036:", sorted(r.smembers("student:1036:sections")),
      " in 74:", r.sismember("student:1036:sections", 74))
print("fewest:", r.zrange("term:2026-08:enrolled", 0, 2, withscores=True))
for section in sections:
    if seats_left(section) == 0:
        r.sadd("term:2026-08:full", section)
print("full:", sorted(r.smembers("term:2026-08:full")))
~~~

~~~text
1036: ['62', '87', '90']  in 74: 0
fewest: [('75', 6.0), ('77', 9.0), ('80', 10.0)]
full: ['73', '78', '86']
~~~

**(b)** Student 1036 takes sections 62, 87 and 90, and `sismember` answers 0: not in section 74. Without
`desc=True`, `zrange` lists from the lowest score: sections 75, 77 and 80 have the fewest enrollments.

**(c)** The full sections are 73, 78 and 86. When a student takes a section's last seat, that section must be added
to `term:2026-08:full` at the same write: the set is a second copy of what the database's rows already say, and
every program that enrolls a student must keep it right.
</details>
<!-- #endregion -->

## Step 3: A cache in front of DuckDB

Now Redis keeps copies of the database's answers. `cached_seats(section)` asks Redis first; when the key is there,
a hit, it uses the copy; when it is not, a miss, it asks the database, stores the answer under the key with an
expiry (3600 seconds unless told otherwise) and uses it. `STATS` counts the hits and the misses. The cell empties
the server with `r.flushdb()`, so the cache starts with no key, then draws 1,000 page views among 2026-08's
sections, with a seed, and reads each section's seats through the cache.

**(a)** Before you run the cell, write in a text cell: how many misses there will be, from the number of sections.

```python
STATS = {"hits": 0, "misses": 0}

def cached_seats(section, ttl=3600):
    """Cache-aside: Redis first; on a miss, DuckDB, and a copy in Redis."""
    key = f"section:{section}:seats"
    value = r.get(key)
    if value is not None:
        STATS["hits"] += 1
        return int(value)
    STATS["misses"] += 1
    answer = seats_left(section)
    r.set(key, answer, ex=ttl)
    return answer

r.flushdb()                                        # an empty cache
rng = np.random.default_rng(2108)
views = rng.choice(sections, size=1000)            # 1,000 page views
for section in views:
    cached_seats(int(section))
print("views:", len(views), " sections viewed:", len(set(views)))
print("hits:", STATS["hits"], " misses:", STATS["misses"])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
views: 1000  sections viewed: 30
hits: 970  misses: 30
~~~
</details>

**(a)** 30 misses, one for each section viewed: the first view of a section finds no key and stores the copy, and
every later view of it within the hour finds the copy. The database answered 30 of the 1,000 views, and the
other 970 were hits.
<!-- #endregion -->

### Your part: the first 50 views

**(b)** In a new cell, empty the server, set `STATS` back to zero and print `len(set(views[:50]))`, the number of
sections the first 50 views reach. Complete the marked line, uncomment the cell and run it.

```python
# r.flushdb()
# STATS = {"hits": 0, "misses": 0}
# print("sections in the first 50 views:", ____)  # <- complete
```

From that number, predict in the text cell below how many of the first 50 views will be misses. Then, in a second
new cell, send only those views through the cache.

```python
# for section in ____:                             # <- complete
#     cached_seats(int(section))
# print("hits:", STATS["hits"], " misses:", STATS["misses"])
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
r.flushdb()
STATS = {"hits": 0, "misses": 0}
print("sections in the first 50 views:", len(set(views[:50])))
~~~

~~~text
sections in the first 50 views: 25
~~~

~~~python
for section in views[:50]:
    cached_seats(int(section))
print("hits:", STATS["hits"], " misses:", STATS["misses"])
~~~

~~~text
hits: 25  misses: 25
~~~

**(b)** The first 50 views reach 25 sections, so 25 misses, and the other 25 views are hits. In this run each
section's first view is a miss and its later views are hits, since the keys expire after an hour and the server
drops none.
</details>
<!-- #endregion -->

## Step 4: Hits and misses, timed

`timed(run, empty)` times one pass over the 30 sections, best of three, in three ways: the database alone with
`seats_left`, the control; then `cached_seats` with the server emptied before each pass, so every call is a miss;
then `cached_seats` again with the keys in place, so every call is a hit. The cell prints two verdicts, not the times. The times are of this notebook:
DuckDB runs inside it, and Redis is a server on the same runtime.

**(a)** Before you run the cell, write in a text cell what each of the two verdicts will print.

```python
def timed(run, empty):
    """Best of three: the time to answer every section of 2026-08 once."""
    times = []
    for _ in range(3):
        if empty:
            r.flushdb()                            # each call will miss
        start = time.perf_counter()
        for section in sections:
            run(section)
        times.append(time.perf_counter() - start)
    return min(times)

database = timed(seats_left, empty=False)          # no cache: the control
misses = timed(cached_seats, empty=True)
hits = timed(cached_seats, empty=False)            # the keys are there now
print("a hit takes under a third of the database's time:", hits < database / 3)
print("a miss takes longer than the database alone:", misses > database)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
a hit takes under a third of the database's time: True
a miss takes longer than the database alone: True
~~~
</details>

**(a)** Both print `True`. A hit is one read from Redis. A miss asks Redis, finds nothing, asks the database and then
stores the copy in Redis: the database's work and two more requests, so it takes longer than the database alone.
These are verdicts for this notebook, this runtime and these 30 small queries, not a rule about Redis and databases.
<!-- #endregion -->

### Your part: Step 3's views, timed

**(b)** In a new cell, write `page_views(run)`, the time of one pass over Step 3's 1,000 views (no best of three, no
flush inside). Empty the server once with `r.flushdb()`, then time one pass through `cached_seats` and one through
`seats_left`, and print the verdict "the cache's time under half the database's".

```python
# def page_views(run):
#     start = time.perf_counter()
#     for section in views:
#         run(int(section))
#     return ____                                  # <- complete
#
# r.flushdb()
# with_cache = page_views(cached_seats)
# without = page_views(seats_left)
# print("the cache's time under half the database's:", ____)  # <- complete
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def page_views(run):
    start = time.perf_counter()
    for section in views:
        run(int(section))
    return time.perf_counter() - start

r.flushdb()
with_cache = page_views(cached_seats)              # 30 misses, then hits
without = page_views(seats_left)
print("the cache's time under half the database's:", with_cache < without / 2)
~~~

~~~text
the cache's time under half the database's: True
~~~

**(b)** `True`. From an empty server, the pass through the cache has 30 misses, which cost more than the database
alone, and 970 hits; the hits make up the difference. Run it again: the verdict is of this runtime, as in (a).
</details>
<!-- #endregion -->

## Step 5: The last seat, cached

Section 74 has one seat left. The cell deletes its key, then reads the seats through the cache and from the
database; student 1036 enrolls; it reads both again; student 1037 tries to enroll; the key is deleted; it reads
both once more.

**(a)** Before you run the cell, write in a text cell: what `enroll(1037, 74)` returns, and the two numbers of the
last line, after the delete.

```python
r.delete("section:74:seats")
print("cache:", cached_seats(74), " database:", seats_left(74))
print("1036 enrolls in 74:", enroll(1036, 74))
print("cache:", cached_seats(74), " database:", seats_left(74))
print("1037 enrolls in 74:", enroll(1037, 74))
r.delete("section:74:seats")                       # invalidation
print("cache:", cached_seats(74), " database:", seats_left(74))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
cache: 1  database: 1
1036 enrolls in 74: True
cache: 1  database: 0
1037 enrolls in 74: False
cache: 0  database: 0
~~~
</details>

After 1036 took the last seat, the cache still answered 1 and the database 0: an old answer, shown with no error.
**(a)** `enroll(1037, 74)` returned `False`: the database's `INSERT` counts the rows of `enrollments`, found no seat
left and added no row, whatever the cache said. After the delete, the next read was a miss, and it copied the
database's 0: the last line is `cache: 0  database: 0`.
<!-- #endregion -->

### Your part: a write that deletes its key

**(b)** In a new cell, write `enroll_cached(student, section)`: it calls `enroll`, then deletes the section's key
whatever `enroll` returned, then returns `enroll`'s result. Try it on section 65: `cached_seats(65)`,
`enroll_cached(1036, 65)`, `cached_seats(65)` and `seats_left(65)`.

**(c)** In the text cell: why delete the key rather than take 1 from it with `r.decr`?

```python
# def enroll_cached(student, section):
#     added = enroll(student, section)
#     ____                                         # <- complete: the copy goes
#     return added
#
# print("cache:", cached_seats(65), " 1036 enrolls in 65:", enroll_cached(1036, 65))
# print("cache:", cached_seats(65), " database:", seats_left(65))
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def enroll_cached(student, section):
    added = enroll(student, section)
    r.delete(f"section:{section}:seats")           # the copy goes
    return added

print("cache:", cached_seats(65), " 1036 enrolls in 65:", enroll_cached(1036, 65))
print("cache:", cached_seats(65), " database:", seats_left(65))
~~~

~~~text
cache: 2  1036 enrolls in 65: True
cache: 1  database: 1
~~~

**(b)** Section 65 had 2 seats left; 1036 enrolled, the key went, and the next read was a miss that copied the
database's 1. The cache and the database agree.

**(c)** A `decr` would keep a second count, which would have to apply the database's rule too (a refused enrollment
must not change it). And on a key that has expired, or was never copied, a `decr` starts from 0, as Step 1's `incr`
did on the missing views key: it would store -1, with no expiry, and the next reads would show -1 seats. The delete
leaves the count to the database: the next read copies it.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: Caches of your own

**(a)** Write `title(code)`, the database's answer: a course's title from `courses`. Write `cached_title(code)`,
which reads through Redis, keyed `course:{code}:title`, with an expiry of a day (86400 seconds), and counts its hits
and misses in `TITLES`. Ask it for the course of each 2026-08 section, in turn: `codes`, the course codes of the 30
2026-08 sections, from the table `sections` in the order of `section_id`. Print the hits, the misses and the `ttl` of COMP3201's title. Then, from an
empty server, ask for the same 30 titles keyed `section:{id}:title` instead, and print the hits and misses. What
does that key hold beyond the question?

**(b)** Keep the seats left of each 2026-08 section in a sorted set `term:2026-08:seats`, and list the three
sections with the most.

**(c)** For each of Step 3's 1,000 views, add 1 with `r.hincrby` to the section's field in the hash
`term:2026-08:views`. Print the number of fields and the most viewed section with its views.

```python
# TODO: your code here
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def title(code):
    """The database's answer: a course's title."""
    return con.execute(
        "SELECT title FROM courses WHERE course_code = ?", [code]).fetchone()[0]

TITLES = {"hits": 0, "misses": 0}

def cached_title(code):
    """Redis first; on a miss, the database, and a copy for a day."""
    key = f"course:{code}:title"
    value = r.get(key)
    if value is not None:
        TITLES["hits"] += 1
        return value
    TITLES["misses"] += 1
    answer = title(code)
    r.set(key, answer, ex=86400)
    return answer

r.flushdb()                                        # an empty cache
codes = [row[0] for row in con.sql("""
    SELECT course_code FROM sections
    WHERE term = '2026-08' ORDER BY section_id""").fetchall()]
for code in codes:
    cached_title(code)
print("(a) by course: hits", TITLES["hits"], " misses", TITLES["misses"],
      " ttl", r.ttl("course:COMP3201:title"))

r.flushdb()                                        # the same titles, by section
TITLES = {"hits": 0, "misses": 0}
for section, code in zip(sections, codes):
    key = f"section:{section}:title"
    if r.get(key) is not None:
        TITLES["hits"] += 1
    else:
        TITLES["misses"] += 1
        r.set(key, title(code), ex=86400)
print("(a) by section: hits", TITLES["hits"], " misses", TITLES["misses"])

for section in sections:
    r.zadd("term:2026-08:seats", {section: seats_left(section)})
print("(b)", r.zrange("term:2026-08:seats", 0, 2, desc=True, withscores=True))

for section in views:
    r.hincrby("term:2026-08:views", int(section), 1)
counts = r.hgetall("term:2026-08:views")
print("(c)", len(counts), max(counts.items(), key=lambda item: int(item[1])))
~~~

~~~text
(a) by course: hits 8  misses 22  ttl 86400
(a) by section: hits 0  misses 30
(b) [('85', 19.0), ('75', 18.0), ('69', 15.0)]
(c) 30 ('88', '45')
~~~

**(a)** Keyed by course: 8 hits and 22 misses, one miss for each course among the 30 sections; COMP3201's title has
86400 seconds left, a day. Keyed by section: 0 hits and 30 misses, a miss for each section. The question is the
course's title, but the key `section:{id}:title` names the section, more than the question: two sections of one
course get two keys, and the second cannot use the first one's copy.

**(b)** Sections 85, 75 and 69 have the most seats left: 19, 18 and 15. No fourth section ties with 69 at the cut.

**(c)** The hash has 30 fields, one for each section viewed, and section 88 is the most viewed, with 45 views. Its
values are text, `'45'`, so the `key=` of `max` turns each into a number: compared as text, `'9'` would beat `'45'`.
</details>
<!-- #endregion -->

### Exercise 2: Enrollment week

The given cell first reloads `enrollments` from Lesson 2's file, so the week starts from the same rows whatever
Steps 1-5 wrote. `EVENTS` is an enrollment week: 2,000 requests for a section's page, each a view or, about one in
twenty, an attempt to enroll a student. `replay(data, policy)` plays the week for one piece of data, `"title"` (the
section's course title) or `"seats"` (its seats left), under a policy: `"no cache"`, every view asks the database;
`"no delete"`, a view reads through the cache, and a write leaves the key alone; `"delete on write"`, the same, but
a successful enrollment deletes the section's key. For each view it compares what is shown with the database's
answer at that moment, and prints the database queries the views made, the old answers shown, and how many of those
showed a seat that was already gone. The enrollments run in a transaction that `replay` rolls back at the end, so
each replay starts from the same rows. A replay ends within a minute, far sooner than the hour of `ex=3600`, so no key
expires during it, and the two cached policies differ by their deletes alone. Both pieces of data are keyed by section
here, `section:{id}:{data}`, so that one `replay` serves both; for titles that key holds more than the question, as
Exercise 1 (a) found, and the counts below are those of the section key.

```python
path = FOLDER / "enrollments.csv"
if not path.exists():
    path = Path("/tmp/enrollments.csv")            # Setup downloaded it there
con.sql("DROP TABLE enrollments")                  # Lesson 2's rows again,
con.read_csv(str(path)).create("enrollments")      # whatever Steps 1-5 wrote
rng = np.random.default_rng(821)
students = [row[0] for row in con.sql(
    "SELECT student_id FROM students ORDER BY student_id").fetchall()]
EVENTS = []                                        # enrollment week
for _ in range(2000):
    section = int(rng.choice(sections))
    if rng.random() < 0.05:
        EVENTS.append(("enroll", section, int(rng.choice(students))))
    else:
        EVENTS.append(("view", section, None))

def course_title(section):
    """The database's answer: the title of the section's course."""
    return con.execute("""
        SELECT c.title FROM sections AS s
        JOIN courses AS c ON c.course_code = s.course_code
        WHERE s.section_id = ?""", [section]).fetchone()[0]

READS = {"seats": seats_left, "title": course_title}

def replay(data, policy):
    """The week from today's rows: database queries, old answers shown."""
    con.sql("BEGIN")                               # undone at the end
    r.flushdb()
    queries = old = gone = 0
    for kind, section, student in EVENTS:
        key = f"section:{section}:{data}"
        if kind == "enroll":
            if enroll(student, section) and policy == "delete on write":
                r.delete(key)
            continue
        truth = str(READS[data](section))          # the check, not counted
        shown = None if policy == "no cache" else r.get(key)
        if shown is None:
            queries += 1
            shown = truth
            if policy != "no cache":
                r.set(key, shown, ex=3600)
        old += shown != truth
        gone += shown != truth and truth == "0"
    con.sql("ROLLBACK")
    print(f"{data:5} {policy:15} queries {queries:5,}  old {old:3}  gone {gone:3}")

views_n = sum(kind == "view" for kind, _, _ in EVENTS)
print(len(EVENTS), "events:", views_n, "views,",
      len(EVENTS) - views_n, "attempts to enroll")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
2000 events: 1904 views, 96 attempts to enroll
~~~
</details>

The week has 1,904 views and 96 attempts to enroll.
<!-- #endregion -->

In a new cell, run `replay` for `"title"` and for `"seats"` under each of the three policies. Then, by the numbers:

**(a)** Which policy for the titles?

**(b)** Which policy for the seats left?

**(c)** Which system decides an enrollment: the cache or the database?

**(d)** A professor's name on the section's page is changed once a term, by the registrar's program, which does not
know the cache. What keeps an old name from showing for too long?

```python
# TODO: your code here
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**

**(d)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
for data in ["title", "seats"]:
    for policy in ["no cache", "no delete", "delete on write"]:
        replay(data, policy)
~~~

~~~text
title no cache        queries 1,904  old   0  gone   0
title no delete       queries    30  old   0  gone   0
title delete on write queries    97  old   0  gone   0
seats no cache        queries 1,904  old   0  gone   0
seats no delete       queries    30  old 1211  gone 235
seats delete on write queries    97  old   0  gone   0
~~~

**(a)** No delete. Titles show no old answer under any policy, since no enrollment changes a title. No delete asks
the database 30 times, once for each section; delete on write asks it 97 times, as each successful enrollment
deletes a key that held a right answer: deleting what no write changed costs queries.

**(b)** Delete on write. With no delete, 1,211 of the 1,904 views showed an old count, and 235 of those showed a
seat in a section that was already full. Delete on write showed no old answer, with 97 queries instead of 1,904.

**(c)** The database. `enroll` counts the rows of `enrollments` in its `INSERT`, as in Step 5: an old count in the
cache can show a seat, but it cannot give one.

**(d)** No delete reaches it, since the program that writes the name does not know the cache. An expiry does: cache
the name with an `ex=` as long as an old name may show, and the key goes by itself.
</details>
<!-- #endregion -->

## Summary

- Redis keeps each value under a key and answers by the key: `r.set(key, value)` stores it, replacing what the key
  held, and `r.get(key)` returns it as text, or `None` when the key is not there; `int(...)` comes before
  arithmetic. `r.incr` and `r.decr` change a whole number in one command, and Redis checks no rule on the result.
- `r.set(key, value, ex=s)` gives a key an expiry; `r.ttl` returns the seconds left, -1 for no expiry and -2 for no
  key; a plain `set` removes the expiry.
- A hash keeps fields under one key, a set keeps distinct members, and a sorted set lists members by score, tied
  members by their text. Each answers the questions its keys were made for; a set kept for another question is a
  second copy that every write must keep right.
- Cache-aside: Redis first; on a miss, the database, and a copy stored with an expiry. From an empty cache, Step 3's
  1,000 views missed once for each of the 30 sections. A hit beat the database and a miss cost more, in this
  notebook.
- A cached answer is a copy: after a write it is an old answer until its key expires or is deleted. Delete the key
  after each write that changes the answer; the database, not the cache, decides the write.
- Choose per piece of data, by the replay's numbers: what no write changes, cached with no delete; what each write
  changes, deleted on write; what another program changes, bounded by an expiry.
- More practice by hand: the exercises on the
  [exercise page](l21_exercises_redis_cache.qmd), with their solutions. Lesson 22 turns to how a program reaches
  a database server, and what a query built by pasting text into its SQL lets in.

# Lesson 21: Redis Concepts and Practice: Keys, Values and a Cache in Front of the Database

## Learning objectives

By the end of this lesson you will be able to:

- **Store** and read data in Redis from Python with redis-py: (a) values under keys named `kind:id:field`, read back as text, a counter changed with `incr` and `decr`, an expiry given with `ex=` and read with `ttl`; (b) a hash, a set and a sorted set, each chosen for the question it answers by key. *(Apply)*
- **Put** a cache in front of a database: (a) write the read function (Redis first; on a miss, the database, then `set` with `ex=`) and count its hits and misses; (b) delete the key after a write to the database, and time a hit and a miss against the database alone. *(Apply)*
- **Diagnose** a cache or a Redis structure that gives a wrong or an old answer by its cause: a copy not deleted after a write, an expiry removed by a later plain `set`, a key that leaves out part of the question or holds more than it, a number read as text, a counter read and then set instead of `incr` or `decr`, tied members of a sorted set ordered by their text, a decision taken on the cache's count instead of the database's. *(Analyze)*
- **Choose,** for each piece of data an application reads, whether to cache it, its expiry and whether a write deletes its key, by how often it is read and written and what an old answer costs, and justify the choice with measured database queries and old answers. *(Evaluate)*

> **Where this sits:** the first lesson of Module 4. Lesson 20 ended Module 3 with questions asked of MongoDB's documents, stage by stage. This lesson keeps a copy of an answer in Redis, in front of the database that holds the data, so that a page reads it sooner. Lesson 22 turns to how a program connects to a database safely.

> **Practice:** Lab --- Redis keys and a cache · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening (about 30 seconds): it installs Redis, starts the server and loads the university's tables into DuckDB. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each quoted Step, a line asks you to run it and to predict its (a) first. This page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

## Why this matters

**One seat left, twice.** Section 74 of the term 2026-08, a section of COMP3201 with a capacity of 13, has one seat left. A student takes it. The registration page asks Redis how many seats are left: one. DuckDB, the database, says none. Nothing failed. You see both numbers in Step 5 of the lab.

Why does the page ask Redis at all? Redis keeps a copy of the answer where it is quicker to read, so the page need not ask the database at each view; Step 4 of the lab measures how much sooner. The price is the copy itself. Lesson 8 kept the last seat in one place, and Lesson 17 in replicas that the servers keep. Here the program keeps the copy, and the program must end it: until it does, the copy can be old, and nothing says so.

So four questions. What does Redis keep, and how is it asked? (Sections 1 and 2.) How does a cache answer, and when is its answer old? (Section 3.) And what is worth caching? (Section 4.)

## 1. Keys and values

### A key and its value

A **key-value store** keeps each value under a key and answers by the key: given a key, it returns its value, or nothing. Redis is a key-value store, and a server: like PostgreSQL (Lesson 7) and MongoDB, it runs as its own program, and a program reaches it through a client. In Python the client is redis-py, and the lab's Setup makes one, `r = redis.Redis(...)`. Redis keeps its keys in memory.

A **key** is text. By convention it is named `kind:id:field`: `section:74:seats` holds section 74's seats left, and `section:74:views` how many times its page was viewed. The server keeps keys side by side: no table, collection or column is declared before a key is written.

The calls of this section and the next are traced on a toy college of four sections. Students 7 and 8 take two sections each: student 7 sections 1 and 3, student 8 sections 2 and 3.

| section | course     | capacity | enrolled | seats left |
|---------|------------|----------|----------|------------|
| 1       | Calculus I | 20       | 18       | 2          |
| 2       | Databases  | 15       | 15       | 0          |
| 3       | Ecology    | 10       | 9        | 1          |
| 10      | Optics     | 12       | 9        | 3          |

Each part of sections 1 and 2 starts from an empty server. Here are nine calls on section 3, in order, and the reply of each, as Python prints it:

| call                          | reply  |
|-------------------------------|--------|
| `r.set("section:3:seats", 1)` | `True` |
| `r.get("section:3:seats")`    | `'1'`  |
| `r.get("section:4:seats")`    | `None` |
| `r.decr("section:3:seats")`   | `0`    |
| `r.decr("section:3:seats")`   | `-1`   |
| `r.incr("section:3:views")`   | `1`    |
| `r.exists("section:3:seats")` | `1`    |
| `r.delete("section:3:seats")` | `1`    |
| `r.delete("section:3:seats")` | `0`    |

Read them in order.

- `r.set(key, value)` stores a value under the key, replacing any value the key held, and replies `True`.
- `r.get(key)` returns the value as text: `'1'`, not 1. The lab's client is made with `decode_responses=True`, so a reply is a `str`. A key that is not there gives `None`: there is no section 4.
- `r.decr(key)` takes 1 from a whole number in one command and returns the new number; `r.incr(key)` adds 1. The second `decr` goes below 0, to -1. Redis checks no rule on a value: a column of a table with a `CHECK` that it is 0 or more (Lesson 7) would refuse that change.
- `r.incr("section:3:views")` on a key that is not there returns 1: a missing key is counted as 0.
- `r.exists(key)` returns 1: the key is there. `r.delete(key)` removes the key and returns how many keys it removed: 1, then 0, since the second call finds nothing to remove.

**A number comes back as text**

`r.get("section:3:seats")` returns `'1'`, a `str`. Before any arithmetic or comparison, turn it into a number: `int(r.get("section:3:seats"))`.

The lab's server is started so that it keeps nothing on disk; Three more things says what a Redis server can keep there.

### An expiry date

A key can be given an **expiry**: `ex=` in `set` gives it a number of seconds, and when they have passed the key is gone, as if it had been deleted. Redis's documentation calls the seconds a key has left its "time to live", and `r.ttl` returns them:

``` python
r.set(key, value, ex=s)   # the key is gone s seconds from now
r.ttl(key)                # seconds left; -1 no expiry; -2 no such key
```

On the toy, from an empty server, seven calls on section 1, one after the other:

| call                                 | reply  |
|--------------------------------------|--------|
| `r.set("section:1:seats", 2, ex=60)` | `True` |
| `r.ttl("section:1:seats")`           | `60`   |
| `r.ttl("section:2:seats")`           | `-2`   |
| `r.incr("section:1:seats")`          | `3`    |
| `r.ttl("section:1:seats")`           | `60`   |
| `r.set("section:1:seats", 3)`        | `True` |
| `r.ttl("section:1:seats")`           | `-1`   |

Section 2's key was never written, so its `ttl` is -2. The `incr` returns the new number, 3, and keeps the expiry: the next `ttl` is still 60. The plain `set`, with no `ex=`, takes the expiry away: `ttl` gives -1, and the key now stays until it is deleted or given an expiry again. `incr` and `decr` keep a key's expiry; a plain `set` removes it.

The same key on a timeline, set again with `ex=60` at t = 0:

| t (seconds) | call                                 | reply  |
|-------------|--------------------------------------|--------|
| 0           | `r.set("section:1:seats", 2, ex=60)` | `True` |
| 20          | `r.ttl("section:1:seats")`           | `40`   |
| 65          | `r.get("section:1:seats")`           | `None` |
| 65          | `r.ttl("section:1:seats")`           | `-2`   |

At t = 20, $60 - 20 = 40$ seconds are left. At t = 65 the 60 seconds have passed: the key is gone, so `get` gives `None` and `ttl` -2, as for a key never written.

Run Step 1 of the lab now; predict its (a) first.

``` python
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

``` text
section:74:seats holds '1' of type str
views: 1 2
ttl: 2
3 s later: None -2
ttl after a plain set: -1
```

`seats_left(74)` asks DuckDB, and the database's 1 comes back from Redis as `'1'`, a `str`. The views key did not exist: the first `incr` gives 1, the second 2. With `ex=2`, three seconds later the key is gone. And the plain `set` after `ex=60` leaves a key with no expiry, -1.

### Hashes, sets and sorted sets

A value can have a structure. A **hash** holds fields and their values under one key, and each field is read or changed alone. A **set** holds distinct members, in no order. A **sorted set** gives each member a **score** and lists the members by score. Each answers its own question by key.

**A hash.** Section 3's course and capacity under one key. The call, and below it its reply:

``` python
r.hset("section:3", mapping={"course": "Ecology", "capacity": 10})
```

    2

Then one field, and all of them:

| call | reply |
|----|----|
| `r.hget("section:3", "capacity")` | `'10'` |
| `r.hgetall("section:3")` | `{'course': 'Ecology', 'capacity': '10'}` |

`hset` replies with the number of fields it added, 2. Every value comes back as text, the capacity included: `'10'`. A section kept as one JSON text under a key, as a document of Lesson 18, is read and written whole: to change the capacity, a program reads the text, changes it and writes it all back. In a hash one field is changed alone, with `r.hset` of that field or `r.hincrby(key, field, n)`, which adds n to it.

**Sets.** Each student's sections, then the sections both take:

| call                                                           | reply   |
|----------------------------------------------------------------|---------|
| `r.sadd("student:7:sections", 1, 3)`                           | `2`     |
| `r.sadd("student:8:sections", 2, 3)`                           | `2`     |
| `sorted(r.sinter("student:7:sections", "student:8:sections"))` | `['3']` |
| `r.sismember("student:7:sections", 2)`                         | `0`     |

`sadd` replies with the members it added. `r.sinter` returns the members the two sets share, as a Python set, in no order; `sorted(...)` makes it a list. The members are text, `'3'`. `r.sismember` asks whether one member is there: student 7 does not take section 2, so 0. `r.smembers(key)` returns all the members of one set.

**A sorted set.** The sections, each scored by its students enrolled, then listed from the highest score with the scores. The two calls, and below them their replies, in order:

``` python
r.zadd("enrolled", {"1": 18, "2": 15, "3": 9, "10": 9})
r.zrange("enrolled", 0, -1, desc=True, withscores=True)
```

    4
    [('1', 18.0), ('2', 15.0), ('3', 9.0), ('10', 9.0)]

Then three more calls on the same key:

| call                                    | reply                   |
|-----------------------------------------|-------------------------|
| `r.zrange("enrolled", 0, -1)`           | `['10', '3', '2', '1']` |
| `r.zincrby("enrolled", 1, "10")`        | `10.0`                  |
| `r.zrange("enrolled", 0, 2, desc=True)` | `['1', '2', '10']`      |

`r.zadd(key, {member: score})` replies with the members it added, 4. `r.zrange(key, start, stop)` lists the members by score, from the lowest; `desc=True` from the highest, and `withscores=True` gives each score too, as a decimal number. Positions count from 0 and the stop is included: `0, 2` is the first three, and `0, -1` runs to the last.

The members `'3'` and `'10'` are tied at 9. Members with the same score are ordered by their text, and `'10'` comes before `'3'`: text is compared letter by letter, and `'1'` comes before `'3'`. So the ascending list has `'10'` first; `desc=True` reverses that order too, and the descending list has `'3'` before `'10'`. A tie's order says nothing about the numbers, nor about which member came first. `r.zincrby("enrolled", 1, "10")` adds 1 to member `'10'`'s score and returns the new score, 10.0; `'10'` now stands third.

Run Step 2 of the lab now; predict its (a) first.

``` python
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

``` text
{'course': 'COMP3201', 'capacity': '13'}
1084: ['64', '72', '87']
1244: ['64', '72', '73']
both: ['64', '72']
most enrolled: [('64', 22.0), ('79', 19.0), ('89', 18.0), ('76', 18.0), ('66', 18.0)]
```

Section 74's capacity, a whole number in DuckDB, comes back as `'13'`. Each enrollment of the term adds its section to its student's set and 1 to its section's score: `zincrby` on a member not yet there starts it from 0. Students 1084 and 1244 share sections 64 and 72. Sections 89, 76 and 66 are tied at 18, and `desc=True` lists them in reversed text order.

## 2. Asking by key

Redis answers the questions its keys were made for. "How many seats are left in section 3?" has a key, `section:3:seats`. "Which sections have seats left?" is a question about values, and no key holds its answer. Redis can answer it in one of two ways: by reading every key that may hold the answer, or from a structure kept for that question.

On the toy, from an empty server, each section's seats left under its key (2, 0, 1 and 3). Reading every key:

``` python
found = []
for key in r.scan_iter("section:*:seats"):    # every key that matches
    if int(r.get(key)) > 0:
        found.append(key.split(":")[1])
print(sorted(found))
```

`r.scan_iter` goes through the keys that match the pattern, `*` standing for any text. It reads the 4 keys, one `r.get` each, and prints `['1', '10', '3']`: the members in text order. With a thousand sections it would read a thousand keys to answer one question. Redis also has a command that lists the matching keys in one reply, `KEYS` (`r.keys(...)` in redis-py); its documentation warns against using it in a program. `scan_iter` reads the keys a few at a time.

The other way is a set kept for the question: `open`, which holds the sections with seats left, `r.sadd("open", 1, 3, 10)`. Now `r.smembers("open")` answers in one call. But `open` is a second copy of what the seats keys say, and each write that changes the answer must change it too. Take section 3's last seat in its key alone, `r.decr("section:3:seats")` (reply `0`), and `sorted(r.smembers("open"))` still gives `['1', '10', '3']`. Section 3 is listed, and it has no seat.

A database answers a new question with a new query on the same rows. The toy as a table `college` (section_id, course, capacity, enrolled):

``` sql
SELECT section_id FROM college WHERE capacity > enrolled;
```

It returns `1`, `3` and `10`, and nothing was kept for that question beforehand. With Redis, the questions come first and the keys follow them: Lesson 18's rule, choose by how the data is read and written, once more.

## 3. A cache in front of the database

### A cache in front of the database

A **cache** keeps a copy of an answer where it is quicker to read. The way a program uses Redis as a cache in this lesson is called **cache-aside**: the program asks the cache first. If the cache holds the answer, a **hit**, the program uses that copy. If not, a **miss**, the program asks the database, stores the answer in the cache with an expiry, and uses it. The database keeps the data; the cache only copies it.

Step 3 of the lab writes it as a function, `cached_seats`:

``` python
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
```

Line by line: the key is the question, one key a section. `r.get` asks Redis. A value that is not `None` is a hit: it is counted in the dictionary `STATS` and returned as a number, `int(value)`, since Redis returns text. Otherwise it is a miss: counted, the database asked through `seats_left`, its answer stored with an expiry of `ttl` seconds (an hour, unless the call gives another), and returned.

**The toy, on a timeline.** An expiry of 60 seconds; section 1 is asked at t = 0, 10, 40 and 70, and section 3 at t = 5, 30 and 75. No one enrolls, so the database's answers stay 2 and 1.

| t (seconds) | request   | hit or miss | answer shown |
|-------------|-----------|-------------|--------------|
| 0           | section 1 | miss        | 2            |
| 5           | section 3 | miss        | 1            |
| 10          | section 1 | hit         | 2            |
| 30          | section 3 | hit         | 1            |
| 40          | section 1 | hit         | 2            |
| 70          | section 1 | miss        | 2            |
| 75          | section 3 | miss        | 1            |

Section 1's copy is stored at 0 and expires at 60, so the request at 70 misses and stores it again. Section 3's copy is stored at 5 and expires at 65, so the request at 75 misses. That makes 4 misses and 3 hits. Without an expiry, nothing removes a copy: each section misses once, 2 misses, and the other 5 requests hit.

The **hit rate** is the hits over the lookups, the share of requests the cache answered:

$$
\text{hit rate} = \dfrac{\text{hits}}{\text{hits} + \text{misses}}
$$

On the timeline, with the expiry:

$$
\dfrac{3}{3 + 4} = \dfrac{3}{7} \approx 0.43
$$

and without it, $\dfrac{5}{5 + 2} = \dfrac{5}{7} \approx 0.71$.

**Misses, counted before the run.** With no expiry, no delete, no key dropped by the server and one request at a time, a cache that starts empty and stores every answer misses once for each distinct key. The first lookup of a key finds the cache without it, since the cache starts empty: a miss, which stores the answer. Each later lookup of that key finds the copy, since nothing has removed it (no expiry, no delete, no key dropped) and the store finished before the next request began: a hit. So n lookups of d distinct keys give d misses and $n - d$ hits. Take any of the four conditions away and there can be more misses: the timeline above has an expiry, and 4 misses for 2 keys.

Run Step 3 of the lab now; predict its (a) first.

``` python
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

``` text
views: 1000  sections viewed: 30
hits: 970  misses: 30
```

`r.flushdb()` empties the server, so the cache starts empty. The run meets the four conditions: an hour's expiry outlasts it, nothing deletes a key, the lab's server drops no key, and the views come one at a time. So 1,000 views of 30 sections give one miss for each section viewed, 30, and 970 hits: a hit rate of

$$
\dfrac{970}{970 + 30} = 0.97
$$

Run Step 4 of the lab now; predict its (a) first.

``` python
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

``` text
a hit takes under a third of the database's time: True
a miss takes longer than the database alone: True
```

The database alone is the control (Lesson 9): the same 30 answers with no cache. Each timer holds the same work, and the best of three runs is kept (Lesson 16). In this notebook, against this DuckDB, a hit took under a third of the database's time. A miss took longer than the database alone, since it asks Redis, then the database, and then stores the copy.

### An old answer

A cached answer is a copy, as the repeated facts of Lesson 5 were. After a write to the database that changes the answer, the copy is an **old answer**, and nothing says so: no error, no warning. It stays until its key expires or is deleted.

Deleting the key after each such write is called **invalidation**. The next read then misses, and a miss reads the database's new answer. The expiry, when the key has one, bounds how long an old answer lasts with no delete: at most its seconds, counted from the `set` that stored the copy.

On the toy's section 3, with 1 seat left and an expiry of 60 seconds, a student enrolls at t = 20 and takes the last seat. Section 3's page is read at t = 0, 30, 50 and 65. First with no delete:

| t (seconds) | request | hit or miss | answer shown |
|----|----|----|----|
| 0 | read section 3 | miss | 1 |
| 20 | an enrollment takes the last seat (database: 0) |  |  |
| 30 | read section 3 | hit | 1 |
| 50 | read section 3 | hit | 1 |
| 65 | read section 3 | miss | 0 |

The copy stored at 0 holds 1 until it expires at 60, so the reads at 30 and 50 show 1 seat that is gone: two old answers. Then the same, with the key deleted right after the enrollment:

| t (seconds) | request | hit or miss | answer shown |
|----|----|----|----|
| 0 | read section 3 | miss | 1 |
| 20 | an enrollment takes the last seat; `r.delete("section:3:seats")` |  |  |
| 30 | read section 3 | miss | 0 |
| 50 | read section 3 | hit | 0 |
| 65 | read section 3 | hit | 0 |

The read at 30 misses and stores 0, which expires at 90, so the reads at 50 and 65 hit. Both timelines ask the database twice; the first gives two old answers, the second none. Here the delete cost no query and removed both old answers.

Run Step 5 of the lab now; predict its (a) first.

``` python
r.delete("section:74:seats")
print("cache:", cached_seats(74), " database:", seats_left(74))
print("1036 enrolls in 74:", enroll(1036, 74))
print("cache:", cached_seats(74), " database:", seats_left(74))
print("1037 enrolls in 74:", enroll(1037, 74))
r.delete("section:74:seats")                       # invalidation
print("cache:", cached_seats(74), " database:", seats_left(74))
```

``` text
cache: 1  database: 1
1036 enrolls in 74: True
cache: 1  database: 0
1037 enrolls in 74: False
cache: 0  database: 0
```

This is the opening's section. Student 1036 takes the last seat of section 74 in the database, and the cache still answers 1 while the database answers 0: the copy is old, and nothing failed. Student 1037 is refused all the same: `enroll` inserts the row only while a seat is left, a rule kept in its `INSERT` (Lesson 8), so the database's own count decides. The cache's count decided nothing. After the delete, the next read misses and shows 0.

**The database decides a write**

A cached count is for showing. Whether a seat can be taken is decided by the database, with its own count, at the write.

The course has met copies before. Lesson 5's repeated facts were copies to be removed; Lesson 6's denormalized tables were copies on purpose, rebuilt from the normalized ones; Lesson 17's replicas were copies the servers keep. This one the program keeps, and the program ends it, by deleting the key or letting it expire.

## 4. What to cache

Caching is chosen for each piece of data, by three things: how often it is read for each write, what the database's answer costs, and what an old answer costs. Data read often and rarely written is cached with a long expiry. Data written often is cached only with a delete at each write, and an expiry that bounds what a missed delete leaves. A decision, such as whether a seat can be taken, comes from the database.

The toy college's three pieces of data:

| data | reads for each write | an old answer costs | the choice |
|----|----|----|----|
| a course's title | many: each page view reads it, and it is written once a term | little: a title changes rarely | cached a day; no delete at an enrollment, which does not change it |
| seats left | a few: each enrollment writes it | a student shown a seat that is gone | cached, its key deleted at each enrollment, an expiry as a bound |
| the enrollment itself | none: it is the write | a seat given twice | not cached: the database decides (Step 5) |

A title is read at almost every view and changes once a term: a day's copy saves nearly every query, and an old title costs little. Seats left change with each enrollment, so a copy would be old after each one unless the enrollment deletes its key; the expiry is there for the delete that is missed. The enrollment is not read at all: it is the write, and the database decides it.

Delete only the keys a write changes. An enrollment in section 3 deletes `section:3:seats`, not the other sections' keys and not the course's title: deleting a key that no write changed only turns the next hits into misses, each a query to the database.

A choice is checked by counting, on a replay of the requests: how many queries reached the database, and how many answers shown were old. Exercise 2 of the lab replays a week of enrollment that way, for a title and for seats left, with no cache, with no delete and with a delete at each write.

Lesson 1's table "Which system for which job" gains a row: a page read by many, its answer a little old at most, goes to Redis in front of the database, with an expiry and a delete at each write; the decision stays the database's.

## Three more things

1.  **A delete does not close every gap.** A slow reader misses on section 3 and reads the database: 1 seat. Before it stores that answer, a writer takes the seat and deletes the key. Then the reader stores what it read, `r.set("section:3:seats", 1, ex=60)`. The cache now holds 1 and the database 0, until the key expires: the delete came before the old copy. So a delete at each write still comes with an expiry, the bound that remains.
2.  **Lists, and write-through.** Redis has more structures. A list keeps values in order: `r.rpush(key, value)` adds one at its end and `r.lpop(key)` takes one from its start, so a list can serve as a queue. And a program can keep a cache another way, write-through: it writes the database and the cache together. Neither is used in this course.
3.  **Memory and disk.** Redis keeps its keys in memory, and a server can also write them to disk, as snapshots or as a log of its writes, or not at all; Redis's documentation says that no persistence is "sometimes used when caching". A server started with no options writes snapshots; the lab's is started to write nothing. When memory fills, a server can be set to drop keys, which is called eviction. The lab's server has no memory limit, and drops no key.

## Common errors

Each is shown on the toy college, with its fix. One of them, `+ 1` on text, stops with an error. The others raise none: each gives a wrong answer, or, in the second case of 3, costs queries, and nothing says so.

1.  **A number read as text.** `r.get("section:3:seats") + 1` stops with a `TypeError`: text and a number cannot be added. Worse, `r.hget("section:3", "capacity") > "9"` runs and is `False`: `'10'` is compared to `'9'` letter by letter, and `'1'` comes before `'9'`. Fix: `int(...)` on the reply, and `int(r.hget("section:3", "capacity")) > 9` is `True`.
2.  **An expiry removed by a plain `set`.** A program stores section 1's seats with `ex=60`, and later refreshes them with `r.set("section:1:seats", 3)`. The key now has no expiry, and a missed delete leaves its old answer for good. Fix: give `ex=` at each `set`.
3.  **A key that leaves out part of the question, or holds more than it.** A cache that keeps every section's seats under the one key `seats`: section 1's page, asked first, stores 2, and section 3's page then hits and shows 2 as well, though section 3 has 1 seat. The opposite, a key that holds more than the question, gives no wrong answer by itself: section 3's seats kept once for each student, `student:7:section:3:seats` and `student:8:section:3:seats`. Each student's first read is a miss, though both ask the same question, and a write to section 3 must delete every copy: a copy it leaves shows an old answer. Fix: the key holds every input of the question and nothing more, `section:{id}:seats`.
4.  **A counter read and then set.** Two programs record a view of section 1 at once. Each reads the views, 0, and sets them to 0 + 1: the key holds 1, and one view is lost. Two `r.incr("section:1:views")` give 2: each is one command, which no other client's command splits. Fix: `incr` and `decr`.
5.  **Ties of a sorted set read as an order by number or by time.** The members `'3'` and `'10'`, tied at 9, come back as `['10', '3']` ascending: by their text, not because 10 is larger, nor because it was added first. Fix: read the scores; a tie's order means nothing about them.
6.  **A decision taken on the cache's count.** A program that enrolls a student because the cache shows 1 seat left gives a seat that may be gone. Fix: the write goes to the database, which decides with its own count (Step 5).

## A frequent question

**Why not keep everything in Redis?** Because the database gives what Redis does not. It holds the data of record. It answers a new question with a new query, where Redis answers the questions its keys were made for (section 2). It checks the rules it was given, its constraints and keys, at each change (Lesson 7), and a transaction is all or none (Lesson 8). Redis has no constraint: a `decr` takes seats below 0 (section 1).

The difference is not the disk. The lab's DuckDB is in memory, and a Redis server can write its keys to disk (Three more things). What Redis gives is an answer by key, kept in memory, and in this notebook a hit took under a third of the database's time (Step 4). Redis and MongoDB are both called "NoSQL", and they answer different questions. So the database keeps the data, and Redis a copy of the answers read most.

## Exercises

- In the lab, after its five steps, two tasks: *caches of your own* (Exercise 1 of the lab), course titles cached, the sections with most seats left in a sorted set and views kept in a hash; and *enrollment week* (Exercise 2 of the lab), where you choose what to cache for a week of requests and check the choice by counting database queries and old answers.
- In the exercises with solutions, all by hand, on a small shop:
  - *Keys and values*: Exercise 1 on the exercise page, replies call by call, and Exercise 2 on the exercise page, a structure for each question.
  - *A cache*: Exercise 3 on the exercise page, hits and misses on a timeline, and Exercise 4 on the exercise page, a price that changes.
  - *What went wrong*: Exercise 5 on the exercise page, four caches that went wrong, and Exercise 6 on the exercise page, true or false.
  - *What to cache*: Exercise 7 on the exercise page, FoodGo, a delivery app.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Key-value store, Redis, key** | a value asked for by its key | `r = redis.Redis(...)`, the client that reaches the server; keys are text, named `kind:id:field`; no table or column declared |
| **String value, `incr`, `decr`** | a value or a counter under a key | `r.set(key, value)` replaces; `r.get(key)` text, or `None`; `int(...)` before arithmetic; `r.incr`, `r.decr` add or take 1 in one command, a missing key as 0; no rule checked; `r.delete` how many removed |
| **Expiry, `ttl`** | a copy that should not last | `r.set(key, value, ex=s)`; `r.ttl(key)` seconds left, -1 no expiry, -2 no key; `incr` and `decr` keep it, a plain `set` removes it |
| **Hash, set, sorted set** | a value with a structure | `r.hset(key, mapping={...})`, `r.hget`, `r.hgetall`, `r.hincrby`, values as text; `r.sadd`, `r.smembers`, `r.sismember`, `r.sinter`, no order |
|  | a sorted set's scores | `r.zadd(key, {member: score})`, `r.zincrby`; ties by text |
|  | a sorted set, listed | `r.zrange(..., desc=True, withscores=True)` from 0, stop included |
| **The key is the question** | a question about values | read every key, `r.scan_iter("section:*:seats")`, or keep a structure for it, kept right by each write; a database: a new query |
| **Cache, cache-aside, hit, miss** | an answer read often | the cache first; a hit uses the copy; a miss asks the database and stores the answer with `ex=`; hit rate, the hits over the lookups; under the four conditions, d distinct keys give d misses |
| **Old answer, invalidation** | after a write to the database | old, with no error, until its key expires or is deleted; `r.delete(key)` after the write; a slow reader can store an older answer; the database decides the write |
| **What to cache** | choosing, piece by piece | reads for each write, the database's cost, an old answer's cost; rarely written: a long expiry; often written: a delete at each write and an expiry; decisions from the database; count queries and old answers |

## Key points

- Redis keeps each value under a key and answers by the key: `r.get` returns a value as text, or `None` for a key that is not there; `incr` and `decr` change a whole number in one command; `ex=` gives an expiry, `ttl` its seconds left (-1 none, -2 no key), and a plain `set` removes it; a hash holds fields, a set members, a sorted set members ordered by score, ties in their text's order (reversed with `desc=True`).
- Cache-aside: ask the cache first; on a hit use the copy; on a miss ask the database and store its answer with an expiry; with no expiry, no delete, no key dropped by the server and one request at a time, a cache that starts empty and stores every answer misses once for each distinct key, and a miss costs more than asking the database alone.
- A cached answer is a copy: after a write that changes the answer in the database, it stays old, with no error, until its key expires or is deleted; an expiry removed by a plain `set`, a key that leaves out part of the question and numbers compared as text also give wrong answers with no error; the database, not the cache, decides a write.
- Choose what to cache by reads per write, the database's cost and what an old answer costs: rarely written data with a long expiry; often written data with a delete at each write and an expiry as a bound; a decision from the database; then count database queries and old answers to check the choice.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Redis's documentation:** Redis data types, the structures side by side; Redis Strings, values and counters; Redis sorted sets, scores, ranges and ties; EXPIRE, how an expiry is kept and removed; and Redis Python library guide (redis-py), the client the lab uses.

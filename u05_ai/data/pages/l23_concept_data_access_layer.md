# Lesson 23: The Data Access Layer: Separation of Concerns, Connection Pools and Database Independence

## Learning objectives

By the end of this lesson you will be able to:

- **Diagnose** an application's code by its three jobs (the page, the rules, data access): which functions hold connections, SQL and psycopg2, and which of them a change of connection, of a column, of the database or of a page's wording makes you edit. *(Analyze)*
- **Write** the functions through which an application reaches its data: (a) one for each operation the application needs, taking and returning Python values, the pages calling only them; (b) an operation of several statements as one transaction, raising its own exception when a rule refuses it; (c) the same functions for a second database (DuckDB), the pages unchanged, the answers compared. *(Apply)*
- **Manage** an application's connections: (a) a pool that lends a connection and takes it back even when a statement fails, in the one function every operation calls; (b) a pool's size against the server's limit, and the cost of a connection per call, measured. *(Apply)*
- **Judge** an application's data access design (code mixed or layered, a connection per call or a pool and its size, a second database behind the same functions) by what each change costs and what was measured, and choose one for a given use. *(Evaluate)*

> **Where this sits:** the third lesson of Module 4. Lesson 22 sent every input as a parameter, kept the password in `.env` and gave the portal a role with only what its job needs. But the portal still connects, writes SQL and prints in each of its pages. This lesson moves the code that reaches the database into functions of its own, gives them a pool of connections, and runs the same pages on a second database. Lesson 24 builds on those functions, and the final project, *Chat with your data*, reaches its data the same way: through a layer of operations.

> **Practice:** Lab --- The data access layer: concerns, pools and a second database · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening (about 40 seconds): it installs PostgreSQL on the Colab runtime, loads the university of Lesson 2 into a database `university`, and makes Lesson 22's role `portal`, whose password goes to `.env` and is printed nowhere. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each Step, a line asks you to run it and to predict its (a) first; this page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

## Why this matters

**200 calls, 200 server processes.** The portal asks for section 74's seats 200 times. With a connection per call, 200 server processes start and 200 passwords are checked. Through a pool, one process answers all 200, in under a tenth of the time, and the change is one function. Step 4 of the lab measures it.

That last part, *one function*, is not free. Lesson 22's portal still connects, writes SQL and prints in each page, so a change to how it reaches the database is an edit in every page. How a program reaches its database is a job of its own, and where that code lives decides what a change costs. This lesson answers these questions: which code does which job (section 1), what the functions that reach the data return, and how several statements stay one transaction (section 2), what a connection costs and how a pool lends it (section 3), and what changes with the database, and which design suits which use (section 4).

## 1. Three jobs in one function

**A toy college.** The examples of this page start from these rows: three sections, the first one full, and four enrollments.

``` sql
CREATE TABLE sections (section_id INTEGER PRIMARY KEY, course TEXT,
                       capacity INTEGER);
CREATE TABLE enrollments (student INTEGER, section_id INTEGER,
                          PRIMARY KEY (student, section_id));
INSERT INTO sections VALUES (1, 'DB', 2), (2, 'DB', 3), (3, 'AI', 2);
INSERT INTO enrollments VALUES (7, 1), (8, 1), (9, 2), (7, 3);
```

The college's application has four pages, written as Lesson 22 left the portal's. Each page opens its own connection with `psycopg2.connect(**SETTINGS)` (`SETTINGS`, the four values Lesson 22 read from `.env`), sends its SQL with `%s` and a tuple, and closes the connection. The library each page calls is **the driver**: psycopg2, Python's library for PostgreSQL. Three of the pages read:

``` python
import psycopg2

def seats_page_mixed(section):
    db = psycopg2.connect(**SETTINGS)
    cur = db.cursor()
    cur.execute("SELECT s.capacity - count(e.student) FROM sections AS s "
                "LEFT JOIN enrollments AS e ON e.section_id = s.section_id "
                "WHERE s.section_id = %s GROUP BY s.capacity", (section,))
    (left,) = cur.fetchone()
    db.close()
    print(f"Section {section}: seats left {left}")

def class_list_page_mixed(section):
    db = psycopg2.connect(**SETTINGS)
    cur = db.cursor()
    cur.execute("SELECT student FROM enrollments WHERE section_id = %s "
                "ORDER BY student", (section,))
    students = [student for (student,) in cur.fetchall()]
    db.close()
    print(f"Section {section}: students {students}")

def course_page_mixed(section):
    db = psycopg2.connect(**SETTINGS)
    cur = db.cursor()
    cur.execute("SELECT course FROM sections WHERE section_id = %s", (section,))
    (course,) = cur.fetchone()
    db.close()
    print(f"Section {section}: {course}")
```

The fourth page enrolls a student with Lesson 8's rule: it locks the section's row, counts its students, and inserts only while a seat is left. Read each line for the job it does. **The page** reads the input and shows the answer; **the rules** are what the application decides; **data access** is everything that reaches the database: the connection, the SQL, the transaction and the driver. The marks follow one rule:

- every line gets one mark, and a statement written over two lines counts once;
- a line that opens a block takes its block's job: the `def` of a page is page; `try`, `with db.cursor()`, `except psycopg2.Error` and `finally`, around the connection, are data;
- a test goes by what it tests: a rule's threshold (`if taken >= capacity`) is rule, a test of whether a row came back (`row is None`) is page; an `else` takes its test's mark.

``` python
def enroll_page_mixed(student, section):                  # page
    db = psycopg2.connect(**SETTINGS)                     # data
    cur = db.cursor()                                     # data
    cur.execute("SELECT capacity FROM sections "          # data
                "WHERE section_id = %s FOR UPDATE", (section,))
    (capacity,) = cur.fetchone()                          # data
    cur.execute("SELECT count(*) FROM enrollments "       # data
                "WHERE section_id = %s", (section,))
    (taken,) = cur.fetchone()                             # data
    if taken >= capacity:                                 # rule
        print(f"Section {section} is full")               # page
    else:                                                 # rule
        cur.execute("INSERT INTO enrollments VALUES (%s, %s)",   # data
                    (student, section))
        db.commit()                                       # data
        print(f"Student {student} enrolled in {section}") # page
    db.close()                                            # data
```

Three lines of the page (the `def` and the two prints), two of the rules (the test and its `else`), nine of data access. Like the other three, the page has no `try`. Called in this order, from the printed rows, the four pages print:

``` python
seats_page_mixed(1)
seats_page_mixed(2)
class_list_page_mixed(1)
enroll_page_mixed(9, 1)
enroll_page_mixed(9, 3)
seats_page_mixed(3)
course_page_mixed(3)
```

    Section 1: seats left 0
    Section 2: seats left 2
    Section 1: students [7, 8]
    Section 1 is full
    Student 9 enrolled in 3
    Section 3: seats left 0
    Section 3: AI

Section 1 holds two students for two seats, so student 9 is refused there; section 3 had one seat left, and 9 takes it.

**What a change costs.** Now count, for three changes the application may need, the pages that hold what the change touches:

| Change | What it touches | Pages holding it, of 4 |
|----|----|----|
| a pool instead of a connection per call | `connect(` | 4 |
| the column `capacity` renamed | `capacity` | 2 (seats and enroll) |
| DuckDB instead of PostgreSQL | `%s` and `psycopg2` | 4 |

None of the three changes has anything to do with what a page shows or what the college decides, yet each one is an edit in two or four pages. Keeping each job in its own functions is called **separation of concerns**: then a change that concerns one job alone (a column renamed, another database, the wording of a page's message) is an edit in that job's functions only. Code that mixes the jobs holds data access in every page that reads or writes data, and such a change is an edit in each of them.

Run Step 1 of the lab now; predict its (a) first. The portal's pages there are mixed like these, on the university.

## 2. The data access layer

### A layer of operations

The pages should not hold a connection, SQL or the driver. They call functions that do, and get back Python values. Those functions start with one that every other one uses, `connection()`, the only place a connection is opened:

``` python
from contextlib import contextmanager
from types import SimpleNamespace
import psycopg2

@contextmanager
def connection():
    """A new connection: committed at the end, undone on error, closed always."""
    db = psycopg2.connect(**SETTINGS)
    try:
        yield db
        db.commit()
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()
```

Line by line:

1.  `@contextmanager` lets a `with` use the function: the code before `yield` runs when the `with` starts, the `with`'s block runs at `yield`, and the rest runs when the block ends.
2.  `db = psycopg2.connect(**SETTINGS)` opens a new connection: a new session, as in Lesson 8. Without the `autocommit = True` of Lessons 16 and 22, psycopg2 opens a transaction at the connection's first statement and holds it open until `commit` or `rollback`.
3.  `yield db` hands the connection to the `with`'s block.
4.  `db.commit()` runs when the block ended without an error: everything it sent, one transaction since its first statement, is committed together.
5.  `except Exception:` catches an error raised inside the block; `db.rollback()` undoes the transaction, and `raise` sends the same error on to the caller. The function decides nothing about the error: it only makes sure nothing half done stays.
6.  `finally: db.close()` closes the connection whether the block ended well or not.

The functions that read the toy's data each run one statement inside a `with connection()`:

``` python
def seats_left(section):
    with connection() as db, db.cursor() as cur:
        cur.execute("SELECT s.capacity - count(e.student) FROM sections AS s "
                    "LEFT JOIN enrollments AS e ON e.section_id = s.section_id "
                    "WHERE s.section_id = %s GROUP BY s.capacity", (section,))
        row = cur.fetchone()
    return None if row is None else row[0]

def class_list(section):
    with connection() as db, db.cursor() as cur:
        cur.execute("SELECT student FROM enrollments WHERE section_id = %s "
                    "ORDER BY student", (section,))
        return [student for (student,) in cur.fetchall()]

def course_of(section):
    with connection() as db, db.cursor() as cur:
        cur.execute("SELECT course FROM sections WHERE section_id = %s", (section,))
        row = cur.fetchone()
    return None if row is None else row[0]

toy_pg = SimpleNamespace(seats_left=seats_left, class_list=class_list,
                         course_of=course_of)
```

`toy_pg` gathers the functions under one name, so a page receives them as one argument, `dal`, and calls `dal.seats_left(...)`. The pages now hold only the page's job:

``` python
def seats_page(dal, section):
    left = dal.seats_left(section)
    if left is None:
        print(f"No section {section}")
    else:
        print(f"Section {section}: seats left {left}")

def class_list_page(dal, section):
    print(f"Section {section}: students {dal.class_list(section)}")

def course_page(dal, section):
    course = dal.course_of(section)
    if course is None:
        print(f"No section {section}")
    else:
        print(f"Section {section}: {course}")
```

On the printed rows, `seats_left(1)`, `seats_left(2)` and `seats_left(4)` return $0$, $2$ and `None`: section 4 does not exist, so the query returns no row, and the function says so with `None` instead of failing. `class_list(1)` returns the list `[7, 8]`. Each is a Python value: a number, a list, `None`. None of them is a cursor or a connection, which the page would then have to know how to use.

The set of functions through which the rest of the application reaches the database is its **data access layer**. It has one function for each **operation** the application needs, not one for each table: `seats_left` reads two tables, and `seats_left` and `course_of` both read `sections`. The pages reach the data through the layer only. Count the same three changes again, on these functions:

| Change | Pages to edit, of 3 | Layer functions to edit |
|----|----|----|
| a pool | 0 | `connection` |
| `capacity` renamed | 0 | `seats_left` |
| DuckDB | 0 | `connection`, `seats_left`, `class_list`, `course_of` |

The pages hold none of the three. DuckDB's row counts `connection`, whose `psycopg2.connect` changes with the driver, beside the three functions whose SQL holds `%s`.

Run Step 2 of the lab now; predict its (a) first. There the portal's pages take the layer `pg`.

### One operation, one transaction

Enrolling is several statements: lock the section's row, count its students, insert. Lesson 8's rule needs all three to run on one connection, in one transaction: the lock lasts until that transaction ends. So the whole rule goes in the layer, in one operation. When the rule refuses, the operation raises the layer's own exception, `SectionFull`, which the page can catch without knowing anything about psycopg2:

``` python
class SectionFull(Exception):
    """The layer's refusal: no seat left in the section."""

def take_seat(cur, student, section):
    """Lesson 8's rule, on the caller's transaction."""
    cur.execute("SELECT capacity FROM sections "
                "WHERE section_id = %s FOR UPDATE", (section,))
    (capacity,) = cur.fetchone()
    cur.execute("SELECT count(*) FROM enrollments "
                "WHERE section_id = %s", (section,))
    (taken,) = cur.fetchone()
    if taken >= capacity:
        raise SectionFull(section)
    cur.execute("INSERT INTO enrollments VALUES (%s, %s)", (student, section))

def enroll(student, section):
    with connection() as db, db.cursor() as cur:
        take_seat(cur, student, section)

toy_pg.enroll = enroll

def enroll_page(dal, student, section):
    try:
        dal.enroll(student, section)
        print(f"Student {student} enrolled in {section}")
    except SectionFull:
        print(f"Section {section} is full")
```

`SectionFull` raised inside the `with` reaches `connection()`'s `except`: the transaction is undone, its lock released, and the exception goes on to the page, which prints its message. The page catches `SectionFull`, not `psycopg2.Error`: the refusal is the application's, and its name stays the same whatever database answers.

**Two operations are two transactions.** Moving a student from one section to another is a delete and an enrollment. `move` runs both in one `with connection()`; `move_apart` calls two operations, `drop` and then `enroll`:

``` python
def drop(student, section):
    with connection() as db, db.cursor() as cur:
        cur.execute("DELETE FROM enrollments WHERE student = %s "
                    "AND section_id = %s", (student, section))

def move(student, old, new):
    """One operation: the delete and the new seat, one transaction."""
    with connection() as db, db.cursor() as cur:
        cur.execute("DELETE FROM enrollments WHERE student = %s "
                    "AND section_id = %s", (student, old))
        take_seat(cur, student, new)

def move_apart(student, old, new):
    """Two operations, two transactions."""
    drop(student, old)
    enroll(student, new)
```

From the printed rows, move student 9 from section 2 to section 1, which is full. `move(9, 2, 1)` deletes 9's row in section 2, then `take_seat` raises `SectionFull`, and `connection()` undoes the whole transaction, the delete included. A page that catches `SectionFull` prints `Section 1 is full`, and `enrollments` still holds

$$(7, 1),\ (8, 1),\ (9, 2),\ (7, 3)$$

Student 9 stays in section 2. `move_apart(9, 2, 1)`, on the same rows, raises the same `SectionFull`, but `drop` was its own transaction, committed when its `with` ended, before `enroll` started. `enrollments` holds

$$(7, 1),\ (8, 1),\ (7, 3)$$

and student 9 is in neither section. An operation's statements share one connection and one transaction; the layer's exception, or a statement that fails, undoes them all. Two operations, each on its own connection, are two transactions, and the first stays committed when the second fails.

Run Step 3 of the lab now; predict its (a) first. Its cell gives the portal the same operation on the university, where section 74 has one seat left:

``` python
def enroll(student, section):
    """One operation, one transaction: Lesson 8's rule, the row locked."""
    with connection() as db, db.cursor() as cur:
        cur.execute("SELECT capacity FROM sections "
                    "WHERE section_id = %s FOR UPDATE", (section,))
        (capacity,) = cur.fetchone()
        cur.execute("SELECT count(*) FROM enrollments "
                    "WHERE section_id = %s", (section,))
        (taken,) = cur.fetchone()
        if taken >= capacity:
            raise SectionFull(section)       # connection() undoes it all
        cur.execute("INSERT INTO enrollments VALUES "
                    "(%s, %s, DATE '2026-08-20', NULL)", (student, section))

pg.enroll = enroll

def enroll_page(dal, student, section):
    try:
        dal.enroll(student, section)
        print(f"Student {student} enrolled in section {section}")
    except SectionFull:
        print(f"Section {section} is full")

seats_page(pg, 74)
enroll_page(pg, 1002, 74)
enroll_page(pg, 1003, 74)
seats_page(pg, 74)
```

``` text
Section 74: seats left 1
Student 1002 enrolled in section 74
Section 74 is full
Section 74: seats left 0
```

Student 1002 takes 74's last seat, and the operation commits. For 1003 the count reaches the capacity, `SectionFull` undoes the transaction, and the page prints the refusal; 74 ends with no seat left and one row more.

## 3. Connections and pools

### A pool lends connections

A connection is a session (Lesson 8), and it is not cheap. For each one, PostgreSQL starts a server process, and on the lab's server it checks the password. A wrong password shows the check happening; the code adds an `x` to the password from `.env` without ever writing it:

``` python
try:
    psycopg2.connect(**(SETTINGS | {"password": SETTINGS["password"] + "x"}))
except psycopg2.OperationalError as error:
    print(type(error).__name__,
          "FATAL:" + str(error).split("FATAL:")[1].splitlines()[0])
```

    OperationalError FATAL:  password authentication failed for user "portal"

`connection()` of section 2 pays both, the process and the check, at every call. A **connection pool** pays them once: it keeps connections open and lends them. psycopg2 has one, `SimpleConnectionPool(minconn, maxconn, **SETTINGS)`:

- it opens `minconn` connections at once, when it is made;
- `getconn()` lends a connection: an idle one if there is one; else it opens a new one, while fewer than `maxconn` are lent; else it raises `PoolError` at once, with no wait;
- `putconn(db)` takes the connection back: it undoes a transaction the borrower left open, keeps the connection idle while fewer than `minconn` are idle, and closes it otherwise.

Follow a pool of the toy, `SimpleConnectionPool(1, 2, **SETTINGS)`, through five requests `r1` to `r5`. Connections are lettered A, B in the order they open; the last three columns count them after each event.

| Event            | Connection                             | Lent | Idle | Open |
|------------------|----------------------------------------|------|------|------|
| the pool is made | A opened                               | 0    | 1    | 1    |
| `r1` borrows     | A                                      | 1    | 0    | 1    |
| `r1` gives back  | A                                      | 0    | 1    | 1    |
| `r2` borrows     | A                                      | 1    | 0    | 1    |
| `r3` borrows     | B opened                               | 2    | 0    | 2    |
| `r4` borrows     | `PoolError: connection pool exhausted` | 2    | 0    | 2    |
| `r2` gives back  | A                                      | 1    | 1    | 2    |
| `r3` gives back  | B closed                               | 0    | 1    | 1    |
| `r5` borrows     | A                                      | 1    | 0    | 1    |

Row by row: `minconn` is 1, so A opens with the pool. `r1` gets the idle A, and gives it back. `r2` gets A again: no new process, no password. `r3` finds no idle connection and 1 lent, fewer than `maxconn`, so B opens. `r4` finds 2 lent, which is `maxconn`: `PoolError` is raised at once, and `r4` gets nothing. `r2` gives A back: no connection is idle, fewer than `minconn`, so A stays open, idle. `r3` gives B back while A is idle: one idle is already `minconn`, so B is closed. `r5` gets A.

The pool goes into the layer in one place, `connection()`, which borrows instead of connecting and gives back instead of closing:

``` python
from psycopg2.pool import SimpleConnectionPool

POOL = SimpleConnectionPool(1, 2, **SETTINGS)

@contextmanager
def connection():
    """A borrowed connection: committed at the end, undone on error,
    given back always."""
    db = POOL.getconn()
    try:
        yield db
        db.commit()
    except Exception:
        db.rollback()
        raise
    finally:
        POOL.putconn(db)
```

The same `try`, with `putconn` in `finally`. Nothing else in the layer changes, and the pages do not change. `finally` matters more here than before: with `putconn` after the `try` instead of in `finally`, a statement that fails skips it, and the connection stays lent. With `maxconn` 2, two failed operations keep both connections, and every borrow after them raises `PoolError`: the pool has run out though nobody is using it.

### What a connection costs, and how many

Run Step 4 of the lab now; predict its (a) first. It measures the opening example: section 74's seats asked 200 times, through Step 2's `connection()` and through a pool, the best of three runs each.

``` python
per_call = connection                      # Step 2's: a new connection each time
POOL = psycopg2.pool.SimpleConnectionPool(1, 5, **SETTINGS)

@contextmanager
def pooled():
    """The pool's connection(): borrow one, give it back even on error."""
    db = POOL.getconn()
    try:
        yield db
        db.commit()
    except Exception:
        db.rollback()
        raise
    finally:
        POOL.putconn(db)

def timed(lend, calls=200):
    """With `lend` as connection(): the best of three times for `calls`
    seat counts, and the server processes that answered."""
    global connection
    connection = lend                      # every function of the layer uses it
    times = []
    for _ in range(3):
        start = time.perf_counter()
        for _ in range(calls):
            pg.seats_left(74)
        times.append(time.perf_counter() - start)
    processes = {pg.server_process() for _ in range(calls)}
    return min(times), len(processes)

time_new, processes_new = timed(per_call)
time_pool, processes_pool = timed(pooled)
print("a connection per call: 200 calls,", processes_new, "server processes")
print("a pool: 200 calls,", processes_pool, "server process")
share = time_pool / time_new
print("with the pool:", "under a tenth of the time" if share < 0.1
      else "under half the time" if share < 0.5 else "no faster")
```

``` text
a connection per call: 200 calls, 200 server processes
a pool: 200 calls, 1 server process
with the pool: under a tenth of the time
```

With a connection per call, each of the 200 calls started a server process of its own and had its password checked. Through the pool, the calls ran one at a time, each giving its connection back before the next borrowed, so one connection, one process, answered them all. Each call still ran its `SELECT`: the pool saves the connecting, not the query. And the change was one function: `timed` only swaps what `connection` is. In it, `global connection` makes that assignment replace the notebook's `connection`, the name every operation looks up when it runs; without it, the assignment would make a variable local to `timed`.

**The server's limit.** A pool also bounds how many connections a program holds, and that matters because the server has a limit for every program together. PostgreSQL holds at most `max_connections` connections at once, 100 by default, and keeps `superuser_reserved_connections`, 3 by default, for superusers: once $100 - 3 = 97$ connections are open, it refuses every new one except a superuser's. A program that runs one operation at a time, giving each connection back, needs only one connection; a program whose pool may lend up to `maxconn` at once can hold `maxconn`.

Say there are three processes of the toy's application, each with a pool of `maxconn` 30, and no other program connected. At their largest the pools hold $3 \cdot 30 = 90$ connections, at most 97: they fit. A fourth such process would bring it to $4 \cdot 30 = 120$, over 97. In words: every process's pool at its largest, with the other programs' connections, stays within the server's limit less the slots kept for superusers. With $n$ processes, each with a pool of at most $\text{maxconn}$, and $k$ connections held by other programs:

$$n \cdot \text{maxconn} + k \le \text{max\_connections} - \text{superuser\_reserved\_connections}$$

so the largest $\text{maxconn}$ is that difference, less $k$, divided by $n$ and rounded down:

$$\text{maxconn} = \left\lfloor \frac{\text{max\_connections} - \text{superuser\_reserved\_connections} - k}{n} \right\rfloor$$

For four processes and no other program, $n = 4$ and $k = 0$:

$$
\begin{aligned}
\text{maxconn} &= \left\lfloor \frac{100 - 3 - 0}{4} \right\rfloor \\[6pt]
&= \lfloor 24.25 \rfloor \\[6pt]
&= 24
\end{aligned}
$$

And if the three processes keep their pools of 30, a fourth process is the only one with $n = 1$, beside $k = 90$:

$$
\begin{aligned}
\text{maxconn} &= \left\lfloor \frac{100 - 3 - 90}{1} \right\rfloor \\[6pt]
&= 7
\end{aligned}
$$

## 4. Another database, and choosing

### The same pages on another database

A driver, from section 1, is the library through which Python talks to a database: psycopg2 for PostgreSQL, and for DuckDB its own module, `duckdb`. Both follow Python's **DB-API** (PEP 249), so the calls are the same: `connect`, `cursor`, `execute`, `fetchone`, `fetchall`, `commit`, `rollback`. Each module says which version of it it follows, and how its SQL marks a parameter:

``` python
import duckdb
print(psycopg2.apilevel, psycopg2.paramstyle, duckdb.apilevel, duckdb.paramstyle)
```

    2.0 pyformat 2.0 qmark

`pyformat` is psycopg2's `%s`; `qmark` is DuckDB's `?`. The calls are shared; the parameter style is not. The toy on DuckDB is the same tables, made in one in-process database, and the layer written again with `?`:

``` python
con = duckdb.connect()                     # in-process: no server, no pool
con.execute("CREATE TABLE sections (section_id INTEGER PRIMARY KEY, "
            "course TEXT, capacity INTEGER)")
con.execute("CREATE TABLE enrollments (student INTEGER, section_id INTEGER, "
            "PRIMARY KEY (student, section_id))")
con.execute("INSERT INTO sections VALUES (1, 'DB', 2), (2, 'DB', 3), (3, 'AI', 2)")
con.execute("INSERT INTO enrollments VALUES (7, 1), (8, 1), (9, 2), (7, 3)")

def duck_seats_left(section):
    row = con.execute("SELECT s.capacity - count(e.student) FROM sections AS s "
                      "LEFT JOIN enrollments AS e ON e.section_id = s.section_id "
                      "WHERE s.section_id = ? GROUP BY s.capacity",
                      [section]).fetchone()
    return None if row is None else row[0]

def duck_class_list(section):
    rows = con.execute("SELECT student FROM enrollments WHERE section_id = ? "
                       "ORDER BY student", [section]).fetchall()
    return [student for (student,) in rows]

def duck_course_of(section):
    row = con.execute("SELECT course FROM sections WHERE section_id = ?",
                      [section]).fetchone()
    return None if row is None else row[0]

toy_duck = SimpleNamespace(seats_left=duck_seats_left, class_list=duck_class_list,
                           course_of=duck_course_of)
for dal in [toy_pg, toy_duck]:
    print([dal.seats_left(section) for section in [1, 2, 4]], dal.class_list(1))
```

    [0, 2, None] [7, 8]
    [0, 2, None] [7, 8]

Two differences show in this code. DuckDB's connection has `execute` itself: it runs the statement on the connection and returns the connection, whose `fetchone` and `fetchall` read the answer (`con.cursor()` works too). And the code passes its values in a list, where psycopg2's passes a tuple. The toy's DuckDB is in memory, so its layer keeps the one connection `con` open and has no `connection()`: closing `con` would drop its tables. A layer on a DuckDB file, or on a server, would open its connections in a `connection()` of its own, as the layer of section 2 does.

The same values from both layers, so `seats_page`, `class_list_page` and `course_page` print the same on both. Enrolling is where the SQL differs. DuckDB refuses `FOR UPDATE` (Step 5 (b) shows its message), so its enroll cannot lock the row. It uses Lesson 21's one `INSERT`, which adds the row only while a seat is left, in a single statement:

``` python
def duck_enroll(student, section):
    added = con.execute("""
        INSERT INTO enrollments
        SELECT ?, ?
        WHERE (SELECT capacity FROM sections WHERE section_id = ?)
              > (SELECT count(*) FROM enrollments WHERE section_id = ?)""",
        [student, section, section, section]).fetchone()[0]
    if added == 0:
        raise SectionFull(section)

toy_duck.enroll = duck_enroll
```

DuckDB's `INSERT` returns one row, the count of rows it inserted, which `duck_enroll` reads with `fetchone()[0]`; through psycopg2, `take_seat`'s `INSERT` returns no row. `duck_enroll` raises the same `SectionFull`, so `enroll_page` is unchanged too.

**The same SQL, another answer.** Some SQL runs on both and answers otherwise. The percent of each section that is full:

``` sql
SELECT s.section_id, 100 * count(e.student) / s.capacity AS percent_full
FROM sections AS s
LEFT JOIN enrollments AS e ON e.section_id = s.section_id
GROUP BY s.section_id, s.capacity
ORDER BY s.section_id;
```

| Section | Students, capacity | PostgreSQL | DuckDB             |
|---------|--------------------|------------|--------------------|
| 1       | 2 of 2             | 100        | 100.0              |
| 2       | 1 of 3             | 33         | 33.333333333333336 |
| 3       | 1 of 2             | 50         | 50.0               |

PostgreSQL's `/` between two integers keeps an integer and drops the fraction; DuckDB's `/` gives a `DOUBLE`, printed here as Python prints it, the trap of Lesson 16. In DuckDB's layer, `//` instead of `/` gives $100$, $33$ and $50$, as PostgreSQL's `/` between integers does when the divisor is not 0.

So the code that stays the same when the database changes is the code above the layer: the pages. The layer is written again, for the other driver and its SQL, which may refuse a clause or answer otherwise; then the same pages, run on both, are compared. That is **database independence**: of the pages, not of the SQL.

Run Step 5 of the lab now; predict its (a) first. It copies PostgreSQL's rows, as they are after Step 4, into DuckDB, writes the portal's layer again, and runs the same pages on both:

``` python
con = duckdb.connect()                     # in-process: no server, no pool
with connection() as db, db.cursor() as cur:   # PostgreSQL's rows as they are now
    for name in ["courses", "students", "sections", "enrollments"]:
        path = Path("/tmp") / f"{name}_now.csv"
        with open(path, "w") as file:
            cur.copy_expert(f"COPY {name} TO STDOUT (FORMAT csv, HEADER)", file)
        con.read_csv(str(path)).create(name)

def duck_seats_left(section):
    row = con.execute("""
        SELECT s.capacity - count(e.student_id)
        FROM sections AS s
        LEFT JOIN enrollments AS e ON e.section_id = s.section_id
        WHERE s.section_id = ? GROUP BY s.capacity""", [section]).fetchone()
    return None if row is None else row[0]

def duck_class_list(section):
    rows = con.execute("""
        SELECT st.name FROM enrollments AS e
        JOIN students AS st ON st.student_id = e.student_id
        WHERE e.section_id = ? ORDER BY st.name, st.student_id""",
        [section]).fetchall()
    return [name for (name,) in rows]

def duck_enroll(student, section):
    """DuckDB refuses FOR UPDATE: Lesson 21's one INSERT, a row only
    while a seat is left."""
    added = con.execute("""
        INSERT INTO enrollments
        SELECT ?, ?, DATE '2026-08-20', NULL
        WHERE (SELECT capacity FROM sections WHERE section_id = ?)
              > (SELECT count(*) FROM enrollments WHERE section_id = ?)""",
        [student, section, section, section]).fetchone()[0]
    if added == 0:
        raise SectionFull(section)

duck = SimpleNamespace(seats_left=duck_seats_left, class_list=duck_class_list,
                       enroll=duck_enroll)
for dal in [pg, duck]:
    seats_page(dal, 63)
    class_list_page(dal, 63)
    enroll_page(dal, 1003, 73)
```

``` text
Section 63: seats left 1
Section 63: 15 students; first ['Adriana Rosado', 'Daniel Maldonado']
Section 73 is full
Section 63: seats left 1
Section 63: 15 students; first ['Adriana Rosado', 'Daniel Maldonado']
Section 73 is full
```

The first three lines are PostgreSQL's, through `pg`; the last three are DuckDB's, through `duck`. The pages are the ones of Steps 2 and 3, unchanged, and the six lines agree in pairs: that comparison, not the code, is what shows the second layer answers as the first.

### Which design for which use

Three designs for the toy's data access, side by side:

| Design | What a change costs | Connections | Where it fits |
|----|----|----|----|
| mixed | an edit in every page holding it | one per call | code run once |
| layer, a connection per call | an edit in the layer only | one per call, a server process each | few calls |
| layer and pool | an edit in the layer only | one per process at a time, up to `maxconn` | many calls, many at once |

Choose by the changes the application must take and the load it must serve. Code run once, such as an analyst's report, may keep its SQL beside its output: no change will come to pay for a layer. An application that lives, changes and serves many people at once puts its data access in a layer, each operation one transaction, with a pool in each process sized to the server. A second layer, for a second database, is written only when the work needs it, and its pages are compared on both. And the costs are measured, not assumed: Exercise 2 of the lab judges three designs of the portal by what was measured.

## Three more things

1.  **The engine of Lessons 7, 8 and 22, and of the lab's Setup, was a pool.** SQLAlchemy's `create_engine` keeps a `QueuePool` of 5 connections, which may open 10 more when all 5 are lent, and a borrower that finds all 15 lent waits up to 30 seconds for one to come back before it gets an error. psycopg2's `SimpleConnectionPool` raises `PoolError` at once instead. Lesson 24 builds on SQLAlchemy.
2.  **A setting stays on a pooled connection.** Take `SimpleConnectionPool(1, 5, **SETTINGS)` and borrow one connection at a time, so the same connection comes back every time. `SHOW TimeZone` first gives `Etc/UTC`. Borrow, run `SET TIME ZONE 'America/Puerto_Rico'`, commit, give back: the next borrower sees `America/Puerto_Rico`. Borrow, run `SET TIME ZONE 'Europe/Madrid'` and give back without committing: `putconn` undoes the transaction, the `SET` with it, and the next borrower still sees `America/Puerto_Rico`. A committed `SET` stays on the connection for whoever borrows it next; `SET LOCAL` lasts only to the end of its transaction. The same undoing applies to data: an `INSERT INTO enrollments` left uncommitted and given back is gone, and the next borrower counts 0 such rows.
3.  **The lock asks a privilege.** `SELECT ... FOR UPDATE` asks for `UPDATE` on the table, not only `SELECT`. A role with `SELECT` alone is refused: `permission denied for table sections`. That is why the lab's Setup grants the portal `UPDATE (capacity)` on `sections`, a column privilege: enough to lock the row, and no other column can be changed.

`SimpleConnectionPool` is meant for a program with one thread. psycopg2's `ThreadedConnectionPool` is the one for several threads, and PgBouncer is a pool that runs as a server of its own, in front of PostgreSQL, shared by many programs.

## Common errors

1.  **A page that catches `psycopg2.Error`.** The page then holds the driver: on DuckDB's layer the same refusal is not a `psycopg2.Error`, and the page misses it. Catch the layer's exception, `SectionFull`; the layer raises it.

2.  **A layer function that returns its cursor.** The cursor was opened in a `with`, which closed it when the function returned:

    ``` python
    def class_list_cursor(section):
        with connection() as db, db.cursor() as cur:
            cur.execute("SELECT student FROM enrollments "
                        "WHERE section_id = %s", (section,))
            return cur

    try:
        class_list_cursor(1).fetchall()
    except psycopg2.Error as error:
        print(f"{type(error).__name__}: {error}")
    ```

        InterfaceError: cursor already closed

    Return the rows, as Python values: `return cur.fetchall()`, or the list `class_list` builds.

3.  **An operation built from two operations.** `move_apart` calls `drop` and then `enroll`: two transactions, and a refused `enroll` leaves the student in neither section. Put the statements in one operation, on one `with connection()`, as `move` does.

4.  **`putconn` outside `finally`.** A statement that fails skips it, the connection stays lent, and after `maxconn` such failures every borrow raises `PoolError`. Give back in `finally`.

5.  **`psycopg2.connect` inside a function of a layer that has a pool.** That function opens a connection per call after all, with its server process and its password check, beside the pool. Borrow from the pool, through `connection()`.

## A frequent question

**"Isn't a layer just more code?"** Yes, and for code run once that is all it is. It pays when a change comes. The toy's four mixed pages put `connect(` in 4 pages, `capacity` in 2 and `%s` and `psycopg2` in 4. The whole layer of section 2, with `take_seat`, `enroll`, `drop` and `move` (leave `move_apart` aside), against the same changes:

| Change | Pages to edit, of 4 | Layer functions to edit |
|----|----|----|
| a pool | 0 | `connection` |
| `capacity` renamed | 0 | `seats_left`, `take_seat` |
| DuckDB | 0 | `connection`, `seats_left`, `class_list`, `course_of`, `take_seat`, `drop`, `move` |

In mixed code, a pool, a rename and a new database each edit pages; with a layer, only the layer. It pays also when many calls come at once: the pool goes in one function. An analyst's notebook run once may keep its query beside its output, and Lesson 22's parameters still hold there. A layer also lets a page be tested with no database at all, by handing it a fake layer:

``` python
fake = SimpleNamespace(seats_left=lambda section: 0)
seats_page(fake, 1)
```

    Section 1: seats left 0

## Exercises

- In the lab, after its five steps, two tasks: *a term's report on two databases* (Exercise 1 of the lab), where you add an operation to the portal's layer, write it again for DuckDB and compare the page on both; and *three designs, three uses* (Exercise 2 of the lab), where you judge the portal's designs by what each change costs and what was measured.
- In the exercises with solutions, all by hand, on a small shop:
  - *Three jobs*: Exercise 1 on the exercise page, one page's lines by their jobs, and Exercise 2 on the exercise page, what each change touches.
  - *The layer and its operations*: Exercise 3 on the exercise page, a layer's functions, and Exercise 4 on the exercise page, an order, all or nothing.
  - *Pools and another database*: Exercise 5 on the exercise page, a pool, event by event, and Exercise 6 on the exercise page, true or false.
  - *Judging a design*: Exercise 7 on the exercise page, DeskHub, a coworking space.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Separation of concerns** | code that reads input, decides and reaches data | three jobs: the page, the rules, data access, each in its own functions; a change of one job is an edit in its functions only; mixed code holds data access in every page that reads or writes data |
| **Data access layer, operation** | every page that reads or writes data | one function per operation (`seats_left(section)`), not per table; Python values in and out, never a cursor or a connection; a refusal as the layer's own exception (`SectionFull`); the pages reach the data through the layer only |
| **An operation, one transaction** | several statements that stand or fall together | one `with connection()`: committed when it ends, undone whole when a statement fails or the layer raises; two operations are two transactions, and the first stays |
| **A connection's cost, `max_connections`** | a connection per call | a server process and a password check at every call; at most `max_connections` (100) at once from every program, all but superusers refused past `max_connections` less `superuser_reserved_connections` (3) |
| **Connection pool** | many calls | `SimpleConnectionPool(minconn,maxconn,...)`; `getconn()`: an idle one, else a new one while fewer than `maxconn` are lent, else `PoolError` at once; `putconn(db)` in `finally`, undoing a transaction left open |
| **A pool's size** | n processes, k other connections | `n*maxconn+k <= max_connections-reserved`; largest `maxconn`, that difference less k over n, rounded down; one operation at a time needs one |
| **Driver, DB-API, database independence** | another database | psycopg2, `duckdb`: the same calls (`connect`, `cursor`, `execute`, `fetchone`, `commit`, `rollback`); `%s` or `?`; the pages stay, the layer is written again, the answers compared |
| **Judging data access design** | choosing a design | run once: may stay mixed; lives, changes, serves many at once: a layer, each operation one transaction, a pool per process sized to the server; a second layer only when needed; measured, not assumed |

## Key points

- Code that mixes the page, the rules and data access holds connections, SQL and the driver in every page that reads or writes data: a change of connection, of a column or of the database is an edit in each page that holds it; with a data access layer it is an edit in the layer alone, and a change in how a page shows its answer stays in the page.
- A data access layer has a function for each operation, taking and returning Python values; an operation of several statements is one transaction on one connection, undone whole when a statement fails or the layer raises its own exception (`SectionFull`); two operations are two transactions, and the first stays.
- A connection per call starts a server process and checks a password each time; a pool lends open connections: `getconn()` gives an idle one if any, else opens one while fewer than `maxconn` are lent, else raises `PoolError`; `putconn` belongs in `finally`; n processes with pools of `maxconn`, plus k connections of other programs, fit while n times `maxconn`, plus k, is at most `max_connections` minus `superuser_reserved_connections`.
- Judge data access by what each change costs and the load it serves: where an application lives and serves many at once, a layer, each operation one transaction, and a pool sized to the server; a second database through a second layer, its pages compared; code run once may stay mixed.

## Where to go deeper

These are optional: everything the exercises need is on this page.

- **psycopg2:** "psycopg2.pool - Connections pooling", the pool classes and what `getconn` and `putconn` do.
- **Python:** "PEP 249 - Python Database API Specification v2.0", the calls every driver shares, and `apilevel` and `paramstyle`.
- **PostgreSQL 16:** "Connections and Authentication", `max_connections` and `superuser_reserved_connections`.
- **SQLAlchemy 2.0:** "Connection Pooling", the pool behind `create_engine`, the one Lesson 24 uses.

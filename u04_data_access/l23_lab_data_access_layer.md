---
title: "Lab: The Data Access Layer: Separation of Concerns, Connection Pools and Database Independence"
unit: "IV"
lesson: 23
type: lab
runtime: colab
tags: [data access layer, connection pool, psycopg2, DuckDB, transactions, PostgreSQL]
difficulty: intermediate
duration: "80 mins"
---

# Lab: The Data Access Layer: Separation of Concerns, Connection Pools and Database Independence

**Goal:** take a small web portal on the university's database whose pages connect, query and print in one function,
and split it into pages and a layer of operations; run an operation of several statements as one transaction; lend
its connections from a pool and measure what that saves; and put the same pages on DuckDB. This lab goes with the
concept page
[The Data Access Layer: Separation of Concerns, Connection Pools and Database Independence](l23_concept_data_access_layer.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs PostgreSQL, makes the university's database and the portal's role; Step 1 runs three pages that do everything themselves, Step 2 moves their data access into a layer, Step 3 writes an operation of several statements, Step 4 lends the layer's connections from a pool, and Step 5 puts the same pages on DuckDB; the two exercises of *Your Turn* write a term's report on both databases, then judge three designs of the portal. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u04_data_access/l23_lab_data_access_layer.ipynb)

**Start here:** run the Setup first, at the start of class: it installs PostgreSQL, starts the server and loads the
university's files in about 40 seconds. The server stays on this Colab runtime and ends with the session. To start
over, run the Setup again. Step 1's part (c) renames a column and renames it back; Step 3 enrolls student 1002 in
section 74 and its part (d) puts it back; Step 4's part (c) opens connections until the server refuses one, then
closes them.

## Setup

PostgreSQL is installed on this runtime (PostgreSQL 16.16, about 30 seconds); Colab already has the driver psycopg2
(2.9.13) and DuckDB (1.3.2). As the administrator, `postgres`, the Setup makes all of it: the database `university`,
its four tables loaded from Lesson 2's files by Lesson 7's `load`, and Lesson 22's role `portal`, with only what the
portal's statements need: `SELECT` on the four tables; `INSERT` and `DELETE` on `enrollments`; and `UPDATE` on the
column `capacity` of `sections`, which the lock `FOR UPDATE` needs. Without that last privilege, PostgreSQL refuses
the lock with "permission denied for table sections". The role's password goes into the file `.env` and is printed
nowhere; `SETTINGS` holds the four values read from `.env`, ready for `psycopg2.connect(**SETTINGS)`.

The portal's sections: section 74 (COMP3201, term 2026-08) has capacity and enrollments $(13, 12)$, so one seat
left; section 73 is full; section 75 is COMP3201's other section that term.

```python
!apt-get -y -qq install postgresql > /dev/null 2>&1
!service postgresql start > /dev/null
!sudo -u postgres psql -q -c "ALTER USER postgres PASSWORD 'postgres';"
```

```python
import inspect
import os
import secrets
import time
from contextlib import contextmanager
from pathlib import Path
from types import SimpleNamespace

import duckdb
import psycopg2
import psycopg2.pool
import requests
import sqlalchemy
from dotenv import load_dotenv

admin = psycopg2.connect("postgresql://postgres:postgres@localhost/postgres")
admin.autocommit = True                    # CREATE DATABASE runs alone
with admin.cursor() as cur:                # Setup run again: start over
    cur.execute("DROP DATABASE IF EXISTS university WITH (FORCE)")
    cur.execute("DROP ROLE IF EXISTS portal")
    cur.execute("CREATE DATABASE university")
engine = sqlalchemy.create_engine(
    "postgresql+psycopg2://postgres:postgres@localhost/university")
```

```python
TABLES = """
CREATE TABLE courses (
    course_code VARCHAR(8) PRIMARY KEY,
    title       VARCHAR(60) NOT NULL,
    credits     INTEGER NOT NULL,
    prereq_code VARCHAR(8)
);
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name       VARCHAR(60) NOT NULL,
    email      VARCHAR(60),
    dob        DATE NOT NULL
);
CREATE TABLE sections (
    section_id  INTEGER PRIMARY KEY,
    course_code VARCHAR(8) NOT NULL REFERENCES courses (course_code),
    term        VARCHAR(7) NOT NULL,
    emp_id      INTEGER,
    capacity    INTEGER NOT NULL CHECK (capacity > 0)
);
CREATE TABLE enrollments (
    student_id  INTEGER REFERENCES students (student_id),
    section_id  INTEGER REFERENCES sections (section_id),
    enrolled_on DATE NOT NULL,
    grade       VARCHAR(1),
    PRIMARY KEY (student_id, section_id)
);
"""
with engine.begin() as db:
    db.execute(sqlalchemy.text(TABLES))
```

```python
FOLDER = Path("../u01_relational/data/university")   # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/university"

def load(name):
    """Copy the file of the table `name` into it, and count its rows."""
    path = Path("/tmp") / f"{name}.csv"    # a folder the server can read
    if (FOLDER / f"{name}.csv").exists():
        path.write_bytes((FOLDER / f"{name}.csv").read_bytes())
    else:                                  # on Colab: from the course's site
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path.write_bytes(reply.content)
    with engine.begin() as db:
        db.execute(sqlalchemy.text(
            f"COPY {name} FROM '{path}' (FORMAT csv, HEADER)"))
        n = db.execute(sqlalchemy.text(f"SELECT count(*) FROM {name}")).scalar()
    print(f"{name:15} {n} rows accepted")

for name in ["courses", "students", "sections", "enrollments"]:
    load(name)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
courses         24 rows accepted
students        300 rows accepted
sections        90 rows accepted
enrollments     1388 rows accepted
~~~
</details>

The university of the earlier lessons, whole: 1,388 enrollments in 90 sections.
<!-- #endregion -->

The next cell makes the role `portal` with a password that no one types or reads: it is written into `.env`, and the
program reads it from there, as in Lesson 22.

```python
password = secrets.token_urlsafe(16)       # made here, never printed
with admin.cursor() as cur:
    cur.execute("CREATE ROLE portal LOGIN PASSWORD %s", (password,))
with engine.begin() as db:                 # what the portal's statements need
    db.execute(sqlalchemy.text("""
        GRANT SELECT ON courses, students, sections, enrollments TO portal;
        GRANT INSERT, DELETE ON enrollments TO portal;
        GRANT UPDATE (capacity) ON sections TO portal"""))   # for FOR UPDATE
for name in ["PORTAL_HOST", "PORTAL_DB", "PORTAL_USER", "PORTAL_PASSWORD"]:
    os.environ.pop(name, None)             # Setup again: read the new .env
Path(".env").write_text(
    "PORTAL_HOST=localhost\nPORTAL_DB=university\n"
    f"PORTAL_USER=portal\nPORTAL_PASSWORD={password}\n")
del password                               # only the file .env keeps it
load_dotenv(".env")
SETTINGS = {"host": os.environ["PORTAL_HOST"],
            "dbname": os.environ["PORTAL_DB"],
            "user": os.environ["PORTAL_USER"],
            "password": os.environ["PORTAL_PASSWORD"]}
print("role portal made; SETTINGS read from .env, and no cell prints them")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
role portal made; SETTINGS read from .env, and no cell prints them
~~~
</details>
<!-- #endregion -->

Two helpers for the Steps: `mentions(functions, word)` gives the names of the functions whose code holds `word`, so you
can count what a change would make you edit; `first_line(error)` gives a refusal's first line, as the driver gives it.

```python
def mentions(functions, word):
    """The names of the functions whose code holds `word`."""
    return [f.__name__ for f in functions if word in inspect.getsource(f)]

def first_line(error):
    """A refusal's first line, as the driver gives it."""
    return str(error).splitlines()[0]
```

## Step 1: Three jobs in one function

Here is the portal as it might first be written: three pages, each of which connects to the server, sends its SQL
through the driver, decides what the answer means and prints it. The cell shows the seats left in section 74 and its
class list, then tries to enroll student 1001 in section 73.

**(a)** Before you run the cell, write in a text cell: the three lines it prints.

```python
def seats_page_mixed(section):
    """Connection, SQL, driver and page in one function."""
    db = psycopg2.connect(**SETTINGS)
    try:
        with db.cursor() as cur:
            cur.execute("""
                SELECT s.capacity - count(e.student_id)
                FROM sections AS s
                LEFT JOIN enrollments AS e ON e.section_id = s.section_id
                WHERE s.section_id = %s GROUP BY s.capacity""", (section,))
            (left,) = cur.fetchone()
        print(f"Section {section}: seats left {left}")
    except psycopg2.Error as error:
        print("refused:", first_line(error))
    finally:
        db.close()

def class_list_page_mixed(section):
    db = psycopg2.connect(**SETTINGS)
    try:
        with db.cursor() as cur:
            cur.execute("""
                SELECT st.name FROM enrollments AS e
                JOIN students AS st ON st.student_id = e.student_id
                WHERE e.section_id = %s ORDER BY st.name, st.student_id""",
                (section,))
            names = [name for (name,) in cur.fetchall()]
        print(f"Section {section}: {len(names)} students; first {names[:2]}")
    except psycopg2.Error as error:
        print("refused:", first_line(error))
    finally:
        db.close()

def enroll_page_mixed(student, section):
    db = psycopg2.connect(**SETTINGS)
    try:
        with db.cursor() as cur:
            cur.execute("SELECT capacity FROM sections "
                        "WHERE section_id = %s FOR UPDATE", (section,))
            (capacity,) = cur.fetchone()
            cur.execute("SELECT count(*) FROM enrollments "
                        "WHERE section_id = %s", (section,))
            (taken,) = cur.fetchone()
            if taken >= capacity:
                print(f"Section {section} is full")
            else:
                cur.execute("INSERT INTO enrollments VALUES "
                            "(%s, %s, DATE '2026-08-20', NULL)", (student, section))
                print(f"Student {student} enrolled in section {section}")
        db.commit()
    except psycopg2.Error as error:
        db.rollback()
        print("refused:", first_line(error))
    finally:
        db.close()

seats_page_mixed(74)
class_list_page_mixed(74)
enroll_page_mixed(1001, 73)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Section 74: seats left 1
Section 74: 12 students; first ['Adriana Aponte', 'Ana Rivera']
Section 73 is full
~~~
</details>

**(a)** Section 74 has 12 students for a capacity of 13, so 1 seat left, and section 73 is full, so student 1001 is not
enrolled. The pages work. What this step looks at is what each of them holds: the connection, the SQL, the driver's
calls, the rule of the last seat and the wording of the page, all in the same function.
<!-- #endregion -->

### Your part: what a change makes you edit

**(b)** On paper: mark each line of `enroll_page_mixed` as the page (what the user sees), the rules (what the portal
decides) or data access (connecting, SQL, the driver), by the rule of
[section 1 of the concept page](l23_concept_data_access_layer.qmd#c1-concerns). A statement written over two lines
counts as one line. How many lines of each?

**(c)** In a new cell: put the three pages in a list `PAGES_MIXED`, and print, for each of the words `"connect("`,
`"capacity"` and `"%s"`, the pages whose code holds it. Then, as the administrator (through `engine`), rename the
column `capacity` of `sections` to `seats`, run the three pages again, and rename it back. In the text cell: which
pages broke? And which functions would you edit for each change: a pool instead of a connection per call, the
rename, and DuckDB instead of PostgreSQL?

```python
# PAGES_MIXED = [____]
# for word in ["connect(", "capacity", "%s"]:
#     print(f"{word:10}{mentions(PAGES_MIXED, word)}")
```

```python
# with engine.begin() as db:
#     db.execute(sqlalchemy.text("ALTER TABLE sections RENAME COLUMN ____"))
# ____                                     # the three pages again
# with engine.begin() as db:               # put it back
#     db.execute(sqlalchemy.text("ALTER TABLE sections RENAME COLUMN ____"))
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(b)** Page, rules and data access: $(4, 2, 13)$ lines of the 19. The page is the `def` line and the three `print`
lines; the rules are `if taken >= capacity:` and `else:`; data access is the rest: the connection, the `try`, the
cursor, the three `execute` calls and their `fetchone`, the `commit`, the `rollback`, the `except`, the `finally` and
the `close`.

~~~python
PAGES_MIXED = [seats_page_mixed, class_list_page_mixed, enroll_page_mixed]
for word in ["connect(", "capacity", "%s"]:
    print(f"{word:10}{mentions(PAGES_MIXED, word)}")
~~~

~~~text
connect(  ['seats_page_mixed', 'class_list_page_mixed', 'enroll_page_mixed']
capacity  ['seats_page_mixed', 'enroll_page_mixed']
%s        ['seats_page_mixed', 'class_list_page_mixed', 'enroll_page_mixed']
~~~

~~~python
with engine.begin() as db:
    db.execute(sqlalchemy.text(
        "ALTER TABLE sections RENAME COLUMN capacity TO seats"))
seats_page_mixed(74)
class_list_page_mixed(74)
enroll_page_mixed(1001, 73)
with engine.begin() as db:               # put it back
    db.execute(sqlalchemy.text(
        "ALTER TABLE sections RENAME COLUMN seats TO capacity"))
~~~

~~~text
refused: column s.capacity does not exist
Section 74: 12 students; first ['Adriana Aponte', 'Ana Rivera']
refused: column "capacity" does not exist
~~~

**(c)** Broken, of the pages: $(2, 3)$. The two pages whose SQL names `capacity` were refused; the class list does
not name it and still works. Each change is an edit of pages: a pool replaces `psycopg2.connect(...)`, which all three
pages hold; the rename touches the two that hold `capacity`; and DuckDB takes another driver and `?` instead of `%s`,
so all three again. A change of data access is an edit of the pages, because the pages are where the data access is.
</details>
<!-- #endregion -->

## Step 2: A data access layer

The cell moves data access out of the pages. `connection()` lends a connection for one operation: it commits at the
end, undoes everything if something in the operation fails, and closes the connection; for now it opens a new one
on each call. `seats_left`, `class_list` and `server_process` are the layer's operations: they take and return
Python values, and only they hold SQL. `pg` gathers them, and the pages `seats_page(dal, section)` and
`class_list_page(dal, section)` receive the layer they use as `dal` and call only its operations. `SectionFull` is
the layer's own refusal, used from Step 3.

**(a)** Before you run the cell, write in a text cell: the three lines it prints, against Step 1's.

```python
class SectionFull(Exception):
    """The layer's own refusal: the section has no seat left."""

@contextmanager
def connection():
    """Lend a connection for one operation: committed at its end,
    undone if anything in it fails, then closed."""
    db = psycopg2.connect(**SETTINGS)        # a new server process each time
    try:
        yield db
        db.commit()
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()

def seats_left(section):
    """A section's capacity minus its enrollments; None: no such section."""
    with connection() as db, db.cursor() as cur:
        cur.execute("""
            SELECT s.capacity - count(e.student_id)
            FROM sections AS s
            LEFT JOIN enrollments AS e ON e.section_id = s.section_id
            WHERE s.section_id = %s GROUP BY s.capacity""", (section,))
        row = cur.fetchone()
    return None if row is None else row[0]

def class_list(section):
    with connection() as db, db.cursor() as cur:
        cur.execute("""
            SELECT st.name FROM enrollments AS e
            JOIN students AS st ON st.student_id = e.student_id
            WHERE e.section_id = %s ORDER BY st.name, st.student_id""",
            (section,))
        return [name for (name,) in cur.fetchall()]

def server_process():
    """The server process that answers this connection."""
    with connection() as db:
        return db.info.backend_pid

pg = SimpleNamespace(seats_left=seats_left, class_list=class_list,
                     server_process=server_process)

def seats_page(dal, section):
    left = dal.seats_left(section)
    print(f"Section {section}: seats left {left}" if left is not None
          else f"Section {section}: no such section")

def class_list_page(dal, section):
    names = dal.class_list(section)
    print(f"Section {section}: {len(names)} students; first {names[:2]}")

seats_page(pg, 74)
class_list_page(pg, 74)
seats_page(pg, 999)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Section 74: seats left 1
Section 74: 12 students; first ['Adriana Aponte', 'Ana Rivera']
Section 999: no such section
~~~
</details>

**(a)** The first two lines are Step 1's, word for word: the layer changed where the code is, not what the portal
shows. The third is new: section 999 has no row, `seats_left` returns `None`, and the page decides how to say it,
"no such section". The operation answers with a Python value; what the user reads is the page's job.
<!-- #endregion -->

### Your part: an operation and its page

**(b)** In a new cell: write the operation `schedule(student, term)`, which returns the student's
`(section_id, course_code)` pairs in the term, ordered by `section_id`; add it to the layer with
`pg.schedule = schedule`; and write the page `schedule_page(dal, student, term)`, which prints one line such as
`Student 1036, 2026-08: 62 BIOL2101, ...`. Run it for student 1036 in 2026-08.

**(c)** Put the three pages in a list `PAGES` and the layer's functions in `LAYER = [connection, seats_left,
class_list, schedule]`, and print, for each of Step 1's three words, the pages and the layer's functions whose code
holds it.

```python
# def schedule(student, term):
#     with connection() as db, db.cursor() as cur:
#         cur.execute("""____""", (student, term))
#         return cur.fetchall()
#
# pg.schedule = schedule
#
# def schedule_page(dal, student, term):
#     ____
#
# schedule_page(pg, 1036, "2026-08")
```

```python
# PAGES = [seats_page, class_list_page, schedule_page]
# LAYER = [connection, seats_left, class_list, schedule]
# for word in ["connect(", "capacity", "%s"]:
#     print(f"{word:10}pages {____} layer {____}")
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def schedule(student, term):
    """A student's (section_id, course_code) in a term, by section_id."""
    with connection() as db, db.cursor() as cur:
        cur.execute("""
            SELECT s.section_id, s.course_code
            FROM enrollments AS e
            JOIN sections AS s ON s.section_id = e.section_id
            WHERE e.student_id = %s AND s.term = %s
            ORDER BY s.section_id""", (student, term))
        return cur.fetchall()

pg.schedule = schedule

def schedule_page(dal, student, term):
    rows = dal.schedule(student, term)
    print(f"Student {student}, {term}: "
          + ", ".join(f"{section} {course}" for section, course in rows))

schedule_page(pg, 1036, "2026-08")
~~~

~~~text
Student 1036, 2026-08: 62 BIOL2101, 87 PHYS1101, 90 PHYS3101
~~~

**(b)** The operation holds the SQL and returns rows as Python tuples; the page turns them into a line. A change of
wording ("Schedule of 1036") is an edit of `schedule_page` alone.

~~~python
PAGES = [seats_page, class_list_page, schedule_page]
LAYER = [connection, seats_left, class_list, schedule]
for word in ["connect(", "capacity", "%s"]:
    print(f"{word:10}pages {mentions(PAGES, word)}",
          f"layer {mentions(LAYER, word)}")
~~~

~~~text
connect(  pages [] layer ['connection']
capacity  pages [] layer ['seats_left']
%s        pages [] layer ['seats_left', 'class_list', 'schedule']
~~~

**(c)** No page holds any of the three words. A pool is now an edit of `connection` alone, the rename an edit of
`seats_left` alone, and another driver's placeholder an edit of three of the layer's functions; in Step 1 the same
words were in two or three pages each.
</details>
<!-- #endregion -->

## Step 3: One operation, one transaction

Enrolling a student takes three statements: lock the section's row, count its enrollments, insert the row only if a
seat is left. That is Lesson 8's rule of the last seat. In the layer it is one operation, `enroll`: its three
statements run on the one connection that `connection()` lends, so they are one transaction, committed at the end.
When no seat is left, `enroll` raises `SectionFull`, `connection()` undoes the transaction, and the page decides what
to print. The cell shows section 74's seats, enrolls student 1002 and then student 1003 in it, and shows the seats
again.

**(a)** Before you run the cell, write in a text cell: the four lines it prints.

```python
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

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Section 74: seats left 1
Student 1002 enrolled in section 74
Section 74 is full
Section 74: seats left 0
~~~
</details>

**(a)** Student 1002 took the last seat; for student 1003 the count found 13 enrollments for a capacity of 13, the
operation raised `SectionFull`, and the page printed that the section is full. The page catches the layer's own
exception, `SectionFull`, and nothing about the driver: it does not know which statement refused, or that there
were three.
<!-- #endregion -->

### Your part: a move, in one transaction and in two

**(b)** In a new cell: write the operation `move(student, old, new)`, one transaction that deletes the student's
enrollment in `old`, then takes a seat in `new` with `enroll`'s lock, count, `SectionFull` and insert, written in
`move` itself. Add it with `pg.move = move`, and write the page `move_page(dal, student, old, new)`, which prints
`Section 74 is full; student 1001 stays in 75` when the move is refused. Show section 75's seats, run
`move_page(pg, 1001, 75, 74)`, and show 75's seats again.

**(c)** Write `drop(student, section)` as an operation of its own, add it with `pg.drop = drop`, and write
`move_apart(student, old, new)`, which calls `drop`, then `enroll`. Run the same move as
`try: move_apart(1001, 75, 74)` with `except SectionFull: print("Section 74 is full")` (not through `move_page`: its
line would say that 1001 stays in 75). Show section 75's seats. Sections 74 and 75 are both COMP3201 in 2026-08: is
student 1001 in 75, in 74? Use `now = schedule(1001, "2026-08")` and
`print("1001 in 75:", (75, "COMP3201") in now, "in 74:", (74, "COMP3201") in now)`.

**(d)** Put the data back: `enroll(1001, 75)` and `drop(1002, 74)`; then show 74's and 75's seats.

```python
# def move(student, old, new):
#     with connection() as db, db.cursor() as cur:
#         cur.execute("DELETE FROM enrollments "
#                     "WHERE student_id = %s AND section_id = %s", (student, old))
#         ____                 # enroll's lock, count, SectionFull, insert
#
# pg.move = move
#
# def move_page(dal, student, old, new):
#     ____
#
# seats_page(pg, 75)
# move_page(pg, 1001, 75, 74)
# seats_page(pg, 75)
```

```python
# def drop(student, section):
#     ____
#
# pg.drop = drop
#
# def move_apart(student, old, new):
#     ____
#
# ____                                     # the same move, the seats, the schedule
```

```python
# ____                                     # put the data back, then the seats
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def move(student, old, new):
    """Leave `old` and take a seat in `new`: one transaction."""
    with connection() as db, db.cursor() as cur:
        cur.execute("DELETE FROM enrollments "
                    "WHERE student_id = %s AND section_id = %s", (student, old))
        cur.execute("SELECT capacity FROM sections "
                    "WHERE section_id = %s FOR UPDATE", (new,))
        (capacity,) = cur.fetchone()
        cur.execute("SELECT count(*) FROM enrollments "
                    "WHERE section_id = %s", (new,))
        (taken,) = cur.fetchone()
        if taken >= capacity:
            raise SectionFull(new)           # the delete is undone too
        cur.execute("INSERT INTO enrollments VALUES "
                    "(%s, %s, DATE '2026-08-20', NULL)", (student, new))

pg.move = move

def move_page(dal, student, old, new):
    try:
        dal.move(student, old, new)
        print(f"Student {student} moved from section {old} to {new}")
    except SectionFull:
        print(f"Section {new} is full; student {student} stays in {old}")

seats_page(pg, 75)
move_page(pg, 1001, 75, 74)
seats_page(pg, 75)
~~~

~~~text
Section 75: seats left 18
Section 74 is full; student 1001 stays in 75
Section 75: seats left 18
~~~

**(b)** The delete ran first, and section 74 was full; `connection()` undid the whole transaction, the delete with
it, so 75 has 18 seats left before and after, and student 1001 is still in it.

~~~python
def drop(student, section):
    with connection() as db, db.cursor() as cur:
        cur.execute("DELETE FROM enrollments "
                    "WHERE student_id = %s AND section_id = %s", (student, section))

pg.drop = drop

def move_apart(student, old, new):
    """The same move as two operations: two transactions."""
    drop(student, old)
    enroll(student, new)

try:
    move_apart(1001, 75, 74)
except SectionFull:
    print("Section 74 is full")
seats_page(pg, 75)
now = schedule(1001, "2026-08")
print("1001 in 75:", (75, "COMP3201") in now, "in 74:", (74, "COMP3201") in now)
~~~

~~~text
Section 74 is full
Section 75: seats left 19
1001 in 75: False in 74: False
~~~

**(c)** The same refusal, another result: `drop` was an operation of its own, so its transaction was committed
before `enroll` was refused. Section 75 now has 19 seats left, and student 1001 is in neither section. An operation
is one transaction; two operations are two.

~~~python
enroll(1001, 75)
drop(1002, 74)
seats_page(pg, 74)
seats_page(pg, 75)
~~~

~~~text
Section 74: seats left 1
Section 75: seats left 18
~~~

**(d)** The seat counts are back as the Setup left them: 1 seat in 74, 18 in 75. Student 1001's row in 75 is a
new one, with the date `enroll` writes, 2026-08-20.
</details>
<!-- #endregion -->

## Step 4: A pool

Each call of the layer so far opened a connection, and with it a new server process, and closed it at the end. A
pool keeps connections open and lends them. psycopg2's `SimpleConnectionPool(1, 5, ...)` opens one connection at the
start and lends at most five at a time: `POOL.getconn()` borrows one, `POOL.putconn(db)` gives it back. `pooled()` is
`connection()` written for the pool: it gives the connection back in `finally`, so even when a statement fails. Every
operation of the layer gets its connection by calling `connection()`, so `timed(lend)` only has to make
`connection` another function: it times 200 seat counts, the best of three runs, and collects the server processes
that answer 200 calls. In `timed`, `global connection` makes the assignment replace the notebook's
`connection`, the name every operation looks up when it runs; without it, the assignment would make a variable
local to `timed`.

**(a)** Before you run the cell, write in a text cell: the number of server processes each way, and whether the pool
is faster.

```python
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

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
a connection per call: 200 calls, 200 server processes
a pool: 200 calls, 1 server process
with the pool: under a tenth of the time
~~~
</details>

**(a)** A connection is a session, and PostgreSQL answers each session with a server process of its own: 200 calls
with a connection each started 200 processes, one per call, and the pool's 200 calls were all answered by 1. The
pool took under a tenth of the time, and what it saved was the connecting: the query, its SQL and its rows were the
same both ways. The layer's operations and the pages did not change; only `connection` did.
<!-- #endregion -->

### Your part: a connection never given back, and the server's limit

**(b)** In a new cell: write `leaky()`, which is `pooled()` without `try` and `finally`: it borrows, yields, commits
and gives back, one line after the other. Set `connection = leaky` and make six calls `pg.seats_left("x")`, each in
a `try`, printing for each error `attempt`, `type(error).__name__` and `first_line(error)`. Then close the pool with
`POOL.closeall()`, make a new `POOL` as above, set `connection = pooled`, make the six calls again, and show section
74's page.

**(c)** Through `engine`, as the administrator: read `SHOW max_connections` into `limit` and
`SHOW superuser_reserved_connections` into `reserved`, and count into `open_before` the rows of `pg_stat_activity`
whose `backend_type` is `'client backend'`. Print them, and how many pools of 5 fit beside them. Then open
connections as `portal` into a list `held` until the server refuses one; keep the refusal's words as
`refusal = str(error).split("FATAL:")[1].splitlines()[0].strip()`; print how many you opened, then `refusal` on a
line of its own; count the client connections again into `open_now`; and close all of `held`.

```python
# @contextmanager
# def leaky():
#     db = POOL.getconn()
#     ____
#
# connection = leaky
# for attempt in range(1, 7):
#     try:
#         pg.seats_left("x")
#     except Exception as error:
#         print(____)
```

```python
# POOL.closeall()
# POOL = ____
# connection = pooled
# ____                                     # the six calls again, then 74's page
```

```python
# with engine.connect() as db:
#     limit = int(db.execute(sqlalchemy.text("SHOW max_connections")).scalar())
#     reserved = ____
#     open_before = ____
# ____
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
@contextmanager
def leaky():
    """pooled() without try and finally."""
    db = POOL.getconn()
    yield db
    db.commit()
    POOL.putconn(db)

connection = leaky
for attempt in range(1, 7):
    try:
        pg.seats_left("x")
    except Exception as error:
        print(attempt, type(error).__name__, first_line(error))
~~~

~~~text
1 InvalidTextRepresentation invalid input syntax for type integer: "x"
2 InvalidTextRepresentation invalid input syntax for type integer: "x"
3 InvalidTextRepresentation invalid input syntax for type integer: "x"
4 InvalidTextRepresentation invalid input syntax for type integer: "x"
5 InvalidTextRepresentation invalid input syntax for type integer: "x"
6 PoolError connection pool exhausted
~~~

~~~python
POOL.closeall()
POOL = psycopg2.pool.SimpleConnectionPool(1, 5, **SETTINGS)
connection = pooled
for attempt in range(1, 7):
    try:
        pg.seats_left("x")
    except Exception as error:
        print(attempt, type(error).__name__, first_line(error))
seats_page(pg, 74)
~~~

~~~text
1 InvalidTextRepresentation invalid input syntax for type integer: "x"
2 InvalidTextRepresentation invalid input syntax for type integer: "x"
3 InvalidTextRepresentation invalid input syntax for type integer: "x"
4 InvalidTextRepresentation invalid input syntax for type integer: "x"
5 InvalidTextRepresentation invalid input syntax for type integer: "x"
6 InvalidTextRepresentation invalid input syntax for type integer: "x"
Section 74: seats left 1
~~~

**(b)** With `leaky`, the error left the function at `yield`, so the borrowed connection was never given back.
After five such calls, all five of the pool's connections were lent, and the sixth borrow raised `PoolError`. With `pooled`, `finally` gave each connection back, so the sixth call met the same refusal as the others, and
74's page still works.

~~~python
with engine.connect() as db:
    limit = int(db.execute(sqlalchemy.text("SHOW max_connections")).scalar())
    reserved = int(db.execute(sqlalchemy.text(
        "SHOW superuser_reserved_connections")).scalar())
    open_before = db.execute(sqlalchemy.text(
        "SELECT count(*) FROM pg_stat_activity "
        "WHERE backend_type = 'client backend'")).scalar()
print("max_connections", limit, "reserved for superusers", reserved,
      "open already", open_before)
print("pools of 5 that fit beside them:", (limit - reserved - open_before) // 5)
held = []
refusal = None
while refusal is None:
    try:
        held.append(psycopg2.connect(**SETTINGS))
    except psycopg2.OperationalError as error:
        refusal = str(error).split("FATAL:")[1].splitlines()[0].strip()
print(len(held), "more connections opened; then:")
print(refusal)
with engine.connect() as db:
    open_now = db.execute(sqlalchemy.text(
        "SELECT count(*) FROM pg_stat_activity "
        "WHERE backend_type = 'client backend'")).scalar()
print("client connections open at the refusal, with this one:", open_now)
for db in held:
    db.close()
~~~

~~~text
max_connections 100 reserved for superusers 3 open already 3
pools of 5 that fit beside them: 18
94 more connections opened; then:
remaining connection slots are reserved for roles with the SUPERUSER attribute
client connections open at the refusal, with this one: 97
~~~

**(c)** The three connections open already are `admin`, the one `engine` keeps, and the pool's idle one. Of the
server's 100 connections, 3 are kept for superusers, so $\lfloor (100 - 3 - 3)/5 \rfloor = 18$ pools of 5 fit beside them. The
role `portal` opened 94 more before the refusal: $3 + 94 = 97$, which is $100 - 3$. A process with its own pool of
at most 5 can hold 5 connections, so 18 such processes, not 19, fit on this server.
</details>
<!-- #endregion -->

## Step 5: The same pages on DuckDB

If you stopped in Step 4 (b) between its two cells, run its second cell first: it makes a new `POOL` and sets
`connection = pooled`, which this cell uses.

DuckDB runs inside the Python process: there is no server to connect to, and no pool. The cell copies PostgreSQL's
four tables, as they are now, into DuckDB with `copy_expert`, and writes the same operations for DuckDB's driver,
`duckdb`: the same SQL with `?` instead of `%s`, and a list of values instead of a tuple. `duck_enroll` differs more:
it is Lesson 21's one `INSERT`, which adds the row only while a seat is left. `duck` gathers them, and the same three
pages run on `pg`, then on `duck`.

**(a)** Before you run the cell, write in a text cell: the six lines it prints, and which of them differ between
`pg` and `duck`.

```python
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

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Section 63: seats left 1
Section 63: 15 students; first ['Adriana Rosado', 'Daniel Maldonado']
Section 73 is full
Section 63: seats left 1
Section 63: 15 students; first ['Adriana Rosado', 'Daniel Maldonado']
Section 73 is full
~~~
</details>

**(a)** None: the three lines on DuckDB are the three on PostgreSQL. The pages did not change; the second database
took a second layer, with the same operations, the same arguments and the same kinds of answers. Running both and
comparing their lines is how you know the second layer answers as the first.
<!-- #endregion -->

### Your part: the lock, and a schedule on both

**(b)** In a new cell: send DuckDB the lock of Step 3, `SELECT capacity FROM sections WHERE section_id = ? FOR UPDATE`
with section 63, inside a `try`, and print the error's `type(error).__name__` and `first_line(error)`
(`except duckdb.Error as error:`). In the text cell: why is `duck_enroll` not `enroll` with `?`?

**(c)** Write `duck_schedule(student, term)`, add it with `duck.schedule = duck_schedule`, and run Step 2's
`schedule_page` for student 1036 in 2026-08 through `pg`, then `duck`.

```python
# try:
#     con.execute(____, [63])
# except duckdb.Error as error:
#     print(____)
```

```python
# def duck_schedule(student, term):
#     ____
#
# duck.schedule = duck_schedule
# for dal in [pg, duck]:
#     schedule_page(dal, 1036, "2026-08")
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
try:
    con.execute("SELECT capacity FROM sections "
                "WHERE section_id = ? FOR UPDATE", [63])
except duckdb.Error as error:
    print(type(error).__name__, first_line(error))
~~~

~~~text
ParserException Parser Error: SELECT locking clause is not supported!
~~~

**(b)** DuckDB's parser refuses `FOR UPDATE`, so `enroll`'s lock, count and insert cannot be copied with `?`.
`duck_enroll` keeps the same rule, a row only while a seat is left, in one `INSERT` whose `WHERE` counts the seats;
it raises the same `SectionFull`, so `enroll_page` needs no change.

~~~python
def duck_schedule(student, term):
    return con.execute("""
        SELECT s.section_id, s.course_code
        FROM enrollments AS e
        JOIN sections AS s ON s.section_id = e.section_id
        WHERE e.student_id = ? AND s.term = ?
        ORDER BY s.section_id""", [student, term]).fetchall()

duck.schedule = duck_schedule
for dal in [pg, duck]:
    schedule_page(dal, 1036, "2026-08")
~~~

~~~text
Student 1036, 2026-08: 62 BIOL2101, 87 PHYS1101, 90 PHYS3101
Student 1036, 2026-08: 62 BIOL2101, 87 PHYS1101, 90 PHYS3101
~~~

**(c)** The same line from both layers, and `schedule_page` is Step 2's, unchanged.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: A term's report on two databases

This exercise starts from the data as Step 3 (d) put it back: student 1002 not in section 74, student 1001 in 75. If
you skipped Step 3's part, run its solution's cells (c) and (d) now, then Step 5's first cell again, so that DuckDB's
copy has the same rows.

Write one SQL text, `REPORT`, with `{mark}` where the placeholder goes: for each section of a term, its
`section_id`, its students and `100 * count(e.student_id) / s.capacity`, ordered by that percent descending, then by
`section_id`, five rows. Add `term_report(term)` to `pg` with `REPORT.format(mark="%s")` and `duck_term_report(term)`
to `duck` with `REPORT.format(mark="?")`, both as `term_report`. Write the page `report_page(dal, term)`, which
prints one line per section, `  section S: N students, P% full`. Run it for 2026-08 through both layers, each under a
line `PostgreSQL` or `DuckDB`. Which lines differ, and why? Then write DuckDB's SQL with `//` instead of `/` as
`REPORT_DUCK`, make DuckDB's `term_report` use it, and run the page through `duck` under a line `DuckDB with //`.

**Hint:** [section 2 of Lesson 16's concept page](../u02_analytical/l16_concept_benchmark.qmd#c2-answers) compared how
PostgreSQL and DuckDB divide.

```python
# TODO: REPORT, term_report, duck_term_report, report_page, then REPORT_DUCK
```

<!-- #region -->
<details><summary>Solution</summary>

~~~python
REPORT = """
    SELECT s.section_id, count(e.student_id) AS students,
           100 * count(e.student_id) / s.capacity AS percent
    FROM sections AS s
    LEFT JOIN enrollments AS e ON e.section_id = s.section_id
    WHERE s.term = {mark}
    GROUP BY s.section_id, s.capacity
    ORDER BY percent DESC, s.section_id
    LIMIT 5"""

def term_report(term):
    with connection() as db, db.cursor() as cur:
        cur.execute(REPORT.format(mark="%s"), (term,))
        return cur.fetchall()

def duck_term_report(term):
    return con.execute(REPORT.format(mark="?"), [term]).fetchall()

pg.term_report = term_report
duck.term_report = duck_term_report

def report_page(dal, term):
    for section, students, percent in dal.term_report(term):
        print(f"  section {section}: {students} students, {percent}% full")

for name, dal in [("PostgreSQL", pg), ("DuckDB", duck)]:
    print(name)
    report_page(dal, "2026-08")

REPORT_DUCK = REPORT.replace("/ s.capacity", "// s.capacity")

def duck_term_report(term):
    return con.execute(REPORT_DUCK.format(mark="?"), [term]).fetchall()

duck.term_report = duck_term_report
print("DuckDB with //")
report_page(duck, "2026-08")
~~~

~~~text
PostgreSQL
  section 73: 16 students, 100% full
  section 78: 16 students, 100% full
  section 86: 16 students, 100% full
  section 62: 15 students, 93% full
  section 63: 15 students, 93% full
DuckDB
  section 73: 16 students, 100.0% full
  section 78: 16 students, 100.0% full
  section 86: 16 students, 100.0% full
  section 62: 15 students, 93.75% full
  section 63: 15 students, 93.75% full
DuckDB with //
  section 73: 16 students, 100% full
  section 78: 16 students, 100% full
  section 86: 16 students, 100% full
  section 62: 15 students, 93% full
  section 63: 15 students, 93% full
~~~

The same sections in the same order, but not the same percents: between two integers, PostgreSQL's `/` keeps the
whole part (1500 / 16 is 93), and DuckDB's divides (93.75), as Lesson 16 showed. Same SQL, two answers, and no
error from either: only running both layers and comparing their lines shows it. With `//`, DuckDB's division between
integers does what PostgreSQL's `/` does, the divisor not 0, and negatives too: PostgreSQL's `-7 / 2`, DuckDB's
`-7 // 2`, PostgreSQL's `7 / 2` and DuckDB's `7 // 2` give, in that order, $(-3, -3, 3, 3)$. The fix went into
DuckDB's layer; `report_page` did not change.
</details>
<!-- #endregion -->

### Exercise 2: Three designs, three uses

Use your outputs of Steps 1, 2, 4 and 5.

**(a)** Make a table with a column for each design: mixed (Step 1), a layer with a connection per call (Step 2), a
layer and a pool (Step 4). Its rows: how many functions outside the layer a pool, the rename and DuckDB each make you
edit; the server processes for 200 calls; the time's verdict, against Step 4's first run, a connection per call.

**(b)** An analyst wants section 74's class list once, today. Which design?

**(c)** Enrollment week: the portal runs as four web processes, each with a pool of its own, on the server of Step 4,
whose administrator's tools hold 7 connections. Which design, and what is the largest `maxconn` each pool can have?
Compute it in the cell below.

**(d)** The reports move to DuckDB and the enrollments stay on PostgreSQL. What changes in the code, and what do you
check?

```python
# TODO: largest maxconn, four pools beside the administrator's 7 connections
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

**(a)**

| | mixed | layer, a connection per call | layer and pool |
|---|---|---|---|
| a pool: functions to edit outside the layer | 3 pages | 0 | 0 |
| the rename: functions to edit outside the layer | 2 pages | 0 | 0 |
| DuckDB: functions to edit outside the layer | 3 pages | 0 | 0 |
| server processes for 200 calls | 200 | 200 | 1 |
| time | the baseline (Step 4's first run) | the baseline (Step 4's first run) | under a tenth of the time |

The counts outside the layer come from Steps 1 and 2: `connect(` in all three mixed pages, `capacity` in two, `%s`
in three, and in no page of the layer's design. Steps 4 and 5 make those edits inside the layer: `connection` alone
for the pool, a second layer for DuckDB. The mixed pages open a connection on each call, as Step 2's layer does, so
their processes are counted as Step 4's first line, and their time is the baseline's.

**(b)** Mixed. A script run once does not change, so a layer saves no edit, and one connection costs nothing worth
pooling.

~~~python
processes, tools = 4, 7
room = 100 - 3 - tools                     # Step 4: max_connections, reserved
maxconn = room // processes
print("maxconn, four pools at most, room:", (maxconn, processes * maxconn, room))
~~~

~~~text
maxconn, four pools at most, room: (22, 88, 90)
~~~

**(c)** A layer and a pool: many short calls, where the connecting is the cost Step 4 removed. Of the 100
connections, 3 are kept for superusers and 7 are the tools', which leaves 90; four pools of at most 22 hold at most
88 of them, and a `maxconn` of 23 would allow 92.

**(d)** A second layer for the reports, as `duck` in Step 5; the report pages take it as `dal` and do not change, and
the enrollment pages keep `pg`. What you check is the numbers: run each report through both layers and compare the
lines, as in Exercise 1 of the lab, where `/` gave 93 on PostgreSQL and 93.75 on DuckDB.
</details>
<!-- #endregion -->

## Summary

- A page that connects, sends SQL and prints holds three jobs, and a change of any one is an edit of every page that
  holds it: in Step 1, a pool or DuckDB touched all three pages, and a renamed column two.
- The layer is the set of operations the pages call: they take and return Python values, and only they hold the
  connection, the SQL and the driver. After Step 2, no page held any of the three words.
- An operation of several statements runs on one connection as one transaction: `move` undid its delete when the
  section was full, while `drop` and then `enroll`, two operations, left the student in neither section.
- A pool keeps connections open and lends them: 200 calls were answered by 1 server process instead of 200. It must
  get each connection back, in `finally`; psycopg2's pool raises `PoolError` when all of them are lent. The server's
  `max_connections` bounds every pool together:
  [section 3 of the concept page](l23_concept_data_access_layer.qmd#c3-limits) says how to size them.
- The same pages ran on DuckDB through a second layer; what differs (a lock, a division) is found by running both and
  comparing. [Section 4 of the concept page](l23_concept_data_access_layer.qmd#c4-choose) and
  [Exercise 7 of the exercise page](l23_exercises_data_access_layer.qmd#exercise-7-advanced) choose a design for a
  use.
- Lesson 24 writes the layer with SQLAlchemy.

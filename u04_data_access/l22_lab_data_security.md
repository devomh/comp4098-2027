---
title: "Lab: Data Security and Connectivity: SQL Injection, Parameters and Credentials"
unit: "IV"
lesson: 22
type: lab
runtime: colab
tags: [SQL injection, parameters, psycopg2, credentials, .env, roles, privileges, PostgreSQL]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Data Security and Connectivity: SQL Injection, Parameters and Credentials

**Goal:** attack a small web portal on the university's database with inputs that change its SQL, then fix it three
ways: send each input as a value, keep its credentials out of the code, and connect it as a role that holds only the
privileges its job needs; and measure, in rows, what each fix stops. This lab goes with the concept page
[Data Security and Connectivity: SQL Injection, Parameters and Credentials](l22_concept_data_security.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs PostgreSQL, makes the university's database and the portal's role; Step 1 reads through an input, Step 2 changes a table through one, Step 3 sends the inputs as parameters, Step 4 takes the password out of the code, and Step 5 connects the portal as its own role; the two exercises of *Your Turn* fix a class list, then judge three versions of the portal against three attacks. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u04_data_access/l22_lab_data_security.ipynb)

**Start here:** run the Setup first, at the start of class: it installs PostgreSQL, starts the server and loads the
university's files in about 40 seconds. The server, and every attack of this lab, stay on this Colab runtime: the
server takes connections from this machine only, and it ends with the session. To start over, run the Setup again.
Step 2 changes section 74's capacity and its part (b) puts it back; Step 5's part (b) removes the row it adds and
takes back the privilege it grants; Exercise 2's `trial` puts 74 back after each attack.

## Setup

The Setup plays the administrator. PostgreSQL 16.16 is installed from Ubuntu's package and started as one server on
this runtime, and its administrator's account, `postgres`, is given the password `postgres` (Exercise 2 asks
whether that is acceptable). psycopg2 2.9.13, python-dotenv 1.2.4 and SQLAlchemy 2.1.10 are already on Colab, so
PostgreSQL is the only install, about 30 seconds of the 40.

```python
!apt-get -y -qq install postgresql > /dev/null 2>&1
!service postgresql start > /dev/null
!sudo -u postgres psql -q -c "ALTER USER postgres PASSWORD 'postgres';"
```

On the administrator's account, the next cell makes the database `university` (dropping the one an earlier run
made) and keeps two connections to the server: `admin`, a psycopg2 connection, and `engine`, an SQLAlchemy engine on
the new database. `CREATE DATABASE` cannot run inside a transaction, hence `admin.autocommit = True`.

```python
import os
import secrets
import subprocess
import textwrap
from pathlib import Path

import psycopg2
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

Five of Lesson 2's tables: the courses, the students, the sections, the enrollments and the students' phones, with
the keys and the rule `CHECK (capacity > 0)` of Lesson 7.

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
CREATE TABLE student_phones (
    student_id   INTEGER REFERENCES students (student_id),
    phone_number VARCHAR(12),
    phone_type   VARCHAR(6) NOT NULL,
    PRIMARY KEY (student_id, phone_number)
);
"""
with engine.begin() as db:
    db.execute(sqlalchemy.text(TABLES))
```

Lesson 7's `load` copies each file into its table and counts the rows the table accepted.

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

for name in ["courses", "students", "sections", "enrollments",
             "student_phones"]:
    load(name)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
courses         24 rows accepted
students        300 rows accepted
sections        90 rows accepted
enrollments     1388 rows accepted
student_phones  149 rows accepted
~~~
</details>
<!-- #endregion -->

The portal gets a role of its own, `portal`, with a password made at random and the privilege `SELECT` on three
tables: `courses`, `sections` and `enrollments`. Not on `students`, not on `student_phones`, and nothing but
reading. The password goes to a file, `.env`, and to no output: the cell deletes the variable once the file is
written. A run of the Setup again first removes the `PORTAL_*` variables from the environment, because
`load_dotenv` keeps a variable that is already set: without that line, Step 4 would connect with the old password and
get `FATAL:  password authentication failed for user "portal"`.

```python
password = secrets.token_urlsafe(16)       # made here, never printed
with admin.cursor() as cur:
    cur.execute("CREATE ROLE portal LOGIN PASSWORD %s", (password,))
with engine.begin() as db:
    db.execute(sqlalchemy.text(
        "GRANT SELECT ON courses, sections, enrollments TO portal"))
for name in ["PORTAL_HOST", "PORTAL_DB", "PORTAL_USER", "PORTAL_PASSWORD"]:
    os.environ.pop(name, None)             # Setup again: Step 4 reads the new .env
Path(".env").write_text(
    "PORTAL_HOST=localhost\nPORTAL_DB=university\n"
    f"PORTAL_USER=portal\nPORTAL_PASSWORD={password}\n")
del password                               # only the file .env keeps it
print("role portal made; its password is in .env, and no cell prints it")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
role portal made; its password is in .env, and no cell prints it
~~~
</details>
<!-- #endregion -->

Two helpers. `run(db, sql, params)` sends one statement as the portal does, on the connection `db`, and prints first
what reaches the server: `cur.mogrify` gives the text that `cur.execute` would send. Then it prints the rows (how
many, and the first two in text order, so that a run gives the same two), or the server's refusal, or, when the last
statement was a change, the server's answer to it (`UPDATE 1`: one row updated). `seats_left(section)` is the
administrator's check, the capacity minus the enrollments; its `:section` is SQLAlchemy's mark for the value given
beside the SQL, in the dictionary.

```python
def run(db, sql, params=None):
    """Send one statement as the portal does. Print what reaches the server,
    then the rows (how many, the first two in text order) or the refusal."""
    with db.cursor() as cur:
        sent = " ".join(cur.mogrify(sql, params).decode().split())
        print(textwrap.fill("sent: " + sent, 84, subsequent_indent="  "))
        try:
            cur.execute(sql, params)
        except psycopg2.Error as error:
            print(textwrap.fill("refused: " + str(error).splitlines()[0], 84,
                                subsequent_indent="  "))
            return None
        if cur.description is None:        # the last statement was a change
            print("no rows; the server answers", cur.statusmessage)
            return []
        rows = cur.fetchall()
    first = sorted(rows, key=str)[:2]
    print(textwrap.fill(f"rows: {len(rows)}; the first two: {first}", 84,
                        subsequent_indent="  "))
    return rows

def seats_left(section):
    """The administrator's check: the capacity minus the enrollments."""
    with engine.connect() as db:
        return db.execute(sqlalchemy.text("""
            SELECT s.capacity - count(e.student_id)
            FROM sections AS s
            LEFT JOIN enrollments AS e ON e.section_id = s.section_id
            WHERE s.section_id = :section
            GROUP BY s.capacity"""), {"section": section}).scalar()
```

## Step 1: A query built from text

The portal's first version, `app`, connects on the administrator's account, with the password written in the code.
Its two pages build their SQL from text: `course_info(db, code)` puts the course code the page received between
quotes, and `my_grades(db, student)` puts the student's number in with no quotes. The cell asks for a course, for
student 1036's grades, and then for a course "code" that holds a quote and more SQL.

**(a)** Before you run the cell, write in a text cell: the SQL that `run` shows for the third call, and what its `--`
does.

```python
app = psycopg2.connect("postgresql://postgres:postgres@localhost/university")
app.autocommit = True                      # version 1: the administrator's account

def course_info(db, code):
    """The course page: its SQL built from text (the wrong way)."""
    return run(db, f"SELECT course_code, title FROM courses "
                   f"WHERE course_code = '{code}'")

def my_grades(db, student):
    """A student's sections and grades: the SQL built from text."""
    return run(db, f"""
        SELECT e.section_id, s.term, e.grade
        FROM enrollments AS e JOIN sections AS s ON s.section_id = e.section_id
        WHERE e.student_id = {student} ORDER BY e.section_id""")

course_info(app, "COMP3201")
my_grades(app, 1036)
course_info(app, "x' UNION SELECT name, email FROM students --")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
sent: SELECT course_code, title FROM courses WHERE course_code = 'COMP3201'
rows: 1; the first two: [('COMP3201', 'Databases')]
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 ORDER BY e.section_id
rows: 9; the first two: [(11, '2025-08', 'A'), (28, '2025-08', 'D')]
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' UNION SELECT
  name, email FROM students --'
rows: 300; the first two: [('Adriana Aponte', 'adriana.aponte@campus.example'),
  ('Adriana Figueroa', 'adriana.figueroa@campus.example')]
~~~
</details>

The first two calls are the portal as its authors meant it: one course, and student 1036's 9 enrollments. The third
call is an injection. **(a)** The server received
`... WHERE course_code = 'x' UNION SELECT name, email FROM students --'`: the input's quote closed the text the code
had opened, so the rest of the input was read as SQL, and its `--` made a comment of the quote the code added at the
end, which would otherwise have been left open. No course has the code `x`, so the `UNION` brought 300 rows, every
student's name and email, through a page that shows courses. The server did not refuse the `SELECT` on `students`:
`app` reads with the administrator's rights.
<!-- #endregion -->

### Your part: every row, every course, every phone

**(b)** In a new cell, call `my_grades(app, "1036 OR true")`. Before you run it, write in the text cell the SQL it
sends and how many rows it returns.

**(c)** Find an input to `course_info` that returns every course, in OWASP's form (a quote, then `OR` and a comparison
that is true). Then one that lists `student_phones`' `phone_number, phone_type` with `UNION`, and the same with
`UNION ALL`. Why do the two counts differ? The query in the last line of the cell finds out.

```python
# my_grades(app, ____)                         # <- complete: 1036 OR true
#
# course_info(app, ____)                       # <- complete: every course
# course_info(app, "x' UNION SELECT ____ FROM student_phones --")
# course_info(app, "x' UNION ALL SELECT ____ FROM student_phones --")
# run(app, """SELECT phone_number, phone_type, count(*) FROM student_phones
#             GROUP BY phone_number, phone_type HAVING count(*) > 1
#             ORDER BY phone_number""")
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
my_grades(app, "1036 OR true")

course_info(app, "x' OR '1'='1")
course_info(app, "x' UNION SELECT phone_number, phone_type FROM student_phones --")
course_info(app, "x' UNION ALL SELECT phone_number, phone_type "
                 "FROM student_phones --")
run(app, """SELECT phone_number, phone_type, count(*) FROM student_phones
            GROUP BY phone_number, phone_type HAVING count(*) > 1
            ORDER BY phone_number""")
~~~

~~~text
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 OR true ORDER BY
  e.section_id
rows: 1388; the first two: [(1, '2025-08', 'A'), (1, '2025-08', 'A')]
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' OR '1'='1'
rows: 24; the first two: [('BIOL1101', 'General Biology'), ('BIOL2101', 'Genetics')]
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' UNION SELECT
  phone_number, phone_type FROM student_phones --'
rows: 147; the first two: [('787-555-0100', 'mobile'), ('787-555-0101', 'mobile')]
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' UNION ALL
  SELECT phone_number, phone_type FROM student_phones --'
rows: 149; the first two: [('787-555-0100', 'mobile'), ('787-555-0101', 'mobile')]
sent: SELECT phone_number, phone_type, count(*) FROM student_phones GROUP BY
  phone_number, phone_type HAVING count(*) > 1 ORDER BY phone_number
rows: 2; the first two: [('787-555-0135', 'home', 2), ('939-555-0157', 'home', 2)]
~~~

**(b)** The condition became `e.student_id = 1036 OR true`, true on every row, and the page returned 1,388 rows:
every enrollment's section and grade, not student 1036's 9.

**(c)** `x' OR '1'='1` made the condition `course_code = 'x' OR '1'='1'`, true on every row: the 24 courses. The
`UNION` returned 147 rows and the `UNION ALL` 149, as many as `student_phones` has. `UNION` keeps one copy of rows
that are equal, and `UNION ALL` keeps them all: two pairs (number, type), `787-555-0135` and `939-555-0157`, both
`home`, are each shared by two students, so `UNION` dropped two rows.
</details>
<!-- #endregion -->

## Step 2: A second statement

`my_grades` puts its input in with no quotes, so an input can end the `SELECT` with a `;` and add a statement of its
own. The cell reads the seats left in section 74 (COMP3201, capacity 13), sends a student "number" that carries an
`UPDATE`, and reads the seats again.

**(a)** Before you run the cell, write in a text cell: the last line it prints.

```python
print("seats left in 74:", seats_left(74))
my_grades(app, "1036; UPDATE sections SET capacity = 40 WHERE section_id = 74 --")
print("seats left in 74:", seats_left(74))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
seats left in 74: 1
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036; UPDATE sections SET
  capacity = 40 WHERE section_id = 74 -- ORDER BY e.section_id
no rows; the server answers UPDATE 1
seats left in 74: 28
~~~
</details>

**(a)** `seats left in 74: 28`. The text sent held two statements, and the server ran both: the `UPDATE` set 74's
capacity to 40, and the `--` made a comment of the `ORDER BY` the code added. The answer `run` printed is the
`UPDATE`'s, the last statement's. A grades page changed a section's capacity, with no error, because `app` has
every privilege: section 74, which had 1 seat left, now shows 28.
<!-- #endregion -->

### Your part: putting 74 back

**(b)** `course_info` puts its input between quotes. In a new cell, write an input to `course_info` that sets 74's
capacity back to 13, then print `seats_left(74)`.

**(c)** In the text cell: which constraint of the table `sections` refuses the capacity 40? And where does Lesson 8's
rule of the last seat live, the rule this change got around?

```python
# course_info(app, "x'; ____ --")              # <- complete: 74's capacity, 13
# print("seats left in 74:", seats_left(74))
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
course_info(app, "x'; UPDATE sections SET capacity = 13 WHERE section_id = 74 --")
print("seats left in 74:", seats_left(74))
~~~

~~~text
sent: SELECT course_code, title FROM courses WHERE course_code = 'x'; UPDATE
  sections SET capacity = 13 WHERE section_id = 74 --'
no rows; the server answers UPDATE 1
seats left in 74: 1
~~~

**(b)** The input's quote closed the code's text, the `;` ended the `SELECT`, and the `--` made a comment of the
code's closing quote. The server answered `UPDATE 1`, and section 74 has 1 seat left again.

**(c)** None. The only rule on the capacity is `CHECK (capacity > 0)`, and 40 passes it. Lesson 8's rule of the
last seat lives in Lesson 8's program, not in a constraint: it counts the section's enrollments with the section's
row locked (`FOR UPDATE`), then sends its `INSERT`. It does not fix the capacity, and the injection changed the
capacity it counts against.
</details>
<!-- #endregion -->

## Step 3: Parameters

The same two pages, with parameters: each `%s` in the SQL is a placeholder, and the value goes beside the SQL, in a
tuple, `cur.execute(sql, (value,))`. psycopg2 writes each value into the SQL as a literal of its type, a number as a
number and a text between quotes, and sends one text; `mogrify`, and so `run`'s line `sent:`, shows that text. The
cell sends Step 1's `UNION` input, Step 1's `"1036 OR true"`, and 1036.

**(a)** Before you run the cell, write in a text cell: the outcome of each call.

```python
def course_info_safe(db, code):
    """The course page with a parameter: the code is sent as one value."""
    return run(db, "SELECT course_code, title FROM courses "
                   "WHERE course_code = %s", (code,))

def my_grades_safe(db, student):
    """A student's sections and grades, the student sent as one value."""
    return run(db, """
        SELECT e.section_id, s.term, e.grade
        FROM enrollments AS e JOIN sections AS s ON s.section_id = e.section_id
        WHERE e.student_id = %s ORDER BY e.section_id""", (student,))

course_info_safe(app, "x' UNION SELECT name, email FROM students --")
my_grades_safe(app, "1036 OR true")
my_grades_safe(app, 1036)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
sent: SELECT course_code, title FROM courses WHERE course_code = 'x'' UNION SELECT
  name, email FROM students --'
rows: 0; the first two: []
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = '1036 OR true' ORDER BY
  e.section_id
refused: invalid input syntax for type integer: "1036 OR true"
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 ORDER BY e.section_id
rows: 9; the first two: [(11, '2025-08', 'A'), (28, '2025-08', 'D')]
~~~
</details>

**(a)** 0 rows, a refusal, then 9 rows. In the first text sent, the input's quote is doubled, `'x''`: inside a
literal, two quotes are one quote character, so the whole input stayed one text value, and no course has that code.
The second input arrived as the text `'1036 OR true'`, and the server, which has to compare it with an integer
column, refused it: `invalid input syntax for type integer: "1036 OR true"`. A student's number, 1036, still returns
the same 9 rows as in Step 1. An input sent as a parameter is a value, whatever it holds.
<!-- #endregion -->

### Your part: two values, and a name

**(b)** Write `term_sections(db, term, course)`, which lists the sections of a course in a term, `section_id` and
`capacity`, in the order of `section_id`, with both inputs as parameters (the SQL is in the cell below). Try it on `("2026-08", "COMP3201")`, then with the term `2026-08' OR '1'='1`.

**(c)** A page that lets the reader choose the column to sort by. Run
`run(app, "SELECT course_code, title FROM courses ORDER BY %s", ("title",))` and read what was sent. Then write
`courses_sorted(db, column)`, which takes the column from a fixed list in the program,
`COLUMNS = ["course_code", "title", "credits"]`, and prints `refused: not a column of the list` for any other input.
Try it on `"title"` and on `"title; DROP TABLE courses"`.

```python
# def term_sections(db, term, course):
#     return run(db, "SELECT section_id, capacity FROM sections "
#                    "WHERE term = %s AND course_code = %s ORDER BY section_id",
#                ____)                         # <- complete: the two values
#
# term_sections(app, "2026-08", "COMP3201")
# term_sections(app, "2026-08' OR '1'='1", "COMP3201")
#
# run(app, "SELECT course_code, title FROM courses ORDER BY %s", ("title",))
#
# COLUMNS = ["course_code", "title", "credits"]
#
# def courses_sorted(db, column):
#     if ____:                                 # <- complete
#         print("refused: not a column of the list")
#         return None
#     return run(db, f"SELECT course_code, title FROM courses ORDER BY {column}")
#
# courses_sorted(app, "title")
# courses_sorted(app, "title; DROP TABLE courses")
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
def term_sections(db, term, course):
    return run(db, "SELECT section_id, capacity FROM sections "
                   "WHERE term = %s AND course_code = %s ORDER BY section_id",
               (term, course))

term_sections(app, "2026-08", "COMP3201")
term_sections(app, "2026-08' OR '1'='1", "COMP3201")

run(app, "SELECT course_code, title FROM courses ORDER BY %s", ("title",))

COLUMNS = ["course_code", "title", "credits"]

def courses_sorted(db, column):
    if column not in COLUMNS:
        print("refused: not a column of the list")
        return None
    return run(db, f"SELECT course_code, title FROM courses ORDER BY {column}")

courses_sorted(app, "title")
courses_sorted(app, "title; DROP TABLE courses")
~~~

~~~text
sent: SELECT section_id, capacity FROM sections WHERE term = '2026-08' AND
  course_code = 'COMP3201' ORDER BY section_id
rows: 2; the first two: [(74, 13), (75, 24)]
sent: SELECT section_id, capacity FROM sections WHERE term = '2026-08'' OR
  ''1''=''1' AND course_code = 'COMP3201' ORDER BY section_id
rows: 0; the first two: []
sent: SELECT course_code, title FROM courses ORDER BY 'title'
refused: non-integer constant in ORDER BY
sent: SELECT course_code, title FROM courses ORDER BY title
rows: 24; the first two: [('BIOL1101', 'General Biology'), ('BIOL2101', 'Genetics')]
refused: not a column of the list
~~~

**(b)** COMP3201 has 2 sections in 2026-08. With the second term, the whole input is one text value, a term no
section has: 0 rows.

**(c)** The parameter was written as a text, `ORDER BY 'title'`, and the server refused it:
`non-integer constant in ORDER BY`. A parameter holds a value, and a column's name is not a value, so a name the
input chooses has to come from the program: `courses_sorted` writes a name only when it is on its list, and then the
text it writes is the list's own. `"title"` returned the 24 courses; the second input never reached the server.
</details>
<!-- #endregion -->

## Step 4: Credentials out of the code

The portal's second version, `web`, connects as the role `portal`. Its code holds no password: `load_dotenv` reads the
file `.env` that the Setup wrote into the environment, and the connection takes its parts one by one from there. The
cell then builds the same connection as an SQLAlchemy URL and prints it.

**(a)** Before you run the cell, write in a text cell: what `print(url)` shows.

```python
load_dotenv(".env")                        # the file Setup wrote
web = psycopg2.connect(host=os.environ["PORTAL_HOST"],
                       dbname=os.environ["PORTAL_DB"],
                       user=os.environ["PORTAL_USER"],
                       password=os.environ["PORTAL_PASSWORD"])
web.autocommit = True                      # version 2: the portal's own role
print("connected as", web.info.user, "to", web.info.dbname)
url = sqlalchemy.URL.create(
    "postgresql+psycopg2", username=os.environ["PORTAL_USER"],
    password=os.environ["PORTAL_PASSWORD"], host=os.environ["PORTAL_HOST"],
    database=os.environ["PORTAL_DB"])
print(url)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
connected as portal to university
postgresql+psycopg2://portal:***@localhost/university
~~~
</details>

**(a)** The URL with `***` where the password goes: printed as text, an SQLAlchemy URL hides its password, while the
object keeps it to connect with. The password is in the file `.env` and in the environment of this session, and in
no cell's code or output.
<!-- #endregion -->

A file `.env` must not reach the repository with the code. The next cell makes a small project folder under git, with
a program, a `.env` and a `.gitignore` that names `.env`, and asks git which files it sees as new
(`git status --short`, where `??` marks a file git does not track yet).

```python
repo = Path("/tmp/portal")                 # a project folder under git
repo.mkdir(exist_ok=True)
(repo / "app.py").write_text('password = os.environ["PORTAL_PASSWORD"]\n')
(repo / ".env").write_text("PORTAL_PASSWORD=only-in-this-file\n")
(repo / ".gitignore").write_text(".env\n")
subprocess.run(["git", "init", "-q"], cwd=repo)
status = subprocess.run(["git", "status", "--short"], cwd=repo,
                        capture_output=True, text=True)
print(status.stdout.strip())
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
?? .gitignore
?? app.py
~~~
</details>

Git lists the program and the `.gitignore`, and not `.env`: the line `.env` of the `.gitignore` keeps it out.
<!-- #endregion -->

### Your part: a connection string, and a file git would add

**(b)** In a new cell, build `portal_engine`, an SQLAlchemy engine on a connection string that
joins `"postgresql+psycopg2://"`, the user, `":"`, the password through `quote(password, safe="")`, `"@"`, the host,
`"/"` and the database, its parts read from the environment. `quote`, from `urllib.parse`, percent-encodes the
password, so that a `@` or a `/` in it is written as a code (`%40`, `%2F`) and is not read as the end of its part.
Run `SELECT current_user` through it, and print `portal_engine.url`.

**(c)** Remove the `.gitignore` with `(repo / ".gitignore").unlink()`, then run `git status --short` again. What does
git see now? Then write the `.gitignore` back, with its line `.env`, and run `git status --short` once more.

```python
# from urllib.parse import quote
#
# user = ____                                  # <- complete: from the environment
# password = ____
# host = ____
# database = ____
# portal_engine = sqlalchemy.create_engine(
#     "postgresql+psycopg2://" + user + ":" + ____ + "@" + host + "/" + database)
# del password                                 # the engine keeps it
# with portal_engine.connect() as db:
#     print("current user:",
#           db.execute(sqlalchemy.text("SELECT current_user")).scalar())
# print(portal_engine.url)
#
# (repo / ".gitignore").unlink()
# status = subprocess.run(____, cwd=repo, capture_output=True, text=True)
# print(status.stdout.strip())
#
# (repo / ".gitignore").write_text(____)       # <- complete: the line .env
# status = subprocess.run(____, cwd=repo, capture_output=True, text=True)
# print(status.stdout.strip())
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
from urllib.parse import quote

user = os.environ["PORTAL_USER"]
password = os.environ["PORTAL_PASSWORD"]
host = os.environ["PORTAL_HOST"]
database = os.environ["PORTAL_DB"]
portal_engine = sqlalchemy.create_engine(
    "postgresql+psycopg2://" + user + ":" + quote(password, safe="")
    + "@" + host + "/" + database)
del password                                 # the engine keeps it
with portal_engine.connect() as db:
    print("current user:",
          db.execute(sqlalchemy.text("SELECT current_user")).scalar())
print(portal_engine.url)

(repo / ".gitignore").unlink()
status = subprocess.run(["git", "status", "--short"], cwd=repo,
                        capture_output=True, text=True)
print(status.stdout.strip())

(repo / ".gitignore").write_text(".env\n")
status = subprocess.run(["git", "status", "--short"], cwd=repo,
                        capture_output=True, text=True)
print(status.stdout.strip())
~~~

~~~text
current user: portal
postgresql+psycopg2://portal:***@localhost/university
?? .env
?? app.py
?? .gitignore
?? app.py
~~~

**(b)** The server answered `portal`: the engine connected as the portal's role, with credentials it read from the
environment. Printed, its URL shows `***` again. This password, made by `secrets.token_urlsafe`, holds only letters,
digits, `-` and `_`, which `quote` leaves as they are; a password with a `@` in it, written in the string with no
encoding, would make the rest of the password read as the host.

**(c)** `?? .env` and `?? app.py`: with no `.gitignore`, `.env` is a new file like any other, one that git would
add, password included, with the next `git add .`. Written back, the `.gitignore` is listed again, `?? .gitignore`
and `?? app.py`, and git no longer sees `.env`.
</details>
<!-- #endregion -->

## Step 5: A role with only what its job needs

`web` reads with the role `portal`'s privileges, not the administrator's. The cell lists them from
`information_schema.role_table_grants`, as the administrator, then sends Step 1's `UNION`, Step 2's `UPDATE` and
`"1036 OR true"` through `web`, with the pages still built from text.

**(a)** Before you run the cell, write in a text cell: the outcome of each of the three calls.

```python
with engine.connect() as db:
    for row in db.execute(sqlalchemy.text("""
            SELECT table_name, privilege_type
            FROM information_schema.role_table_grants
            WHERE grantee = 'portal' ORDER BY table_name""")):
        print(*row)
course_info(web, "x' UNION SELECT name, email FROM students --")
my_grades(web, "1036; UPDATE sections SET capacity = 40 WHERE section_id = 74 --")
my_grades(web, "1036 OR true")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
courses SELECT
enrollments SELECT
sections SELECT
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' UNION SELECT
  name, email FROM students --'
refused: permission denied for table students
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036; UPDATE sections SET
  capacity = 40 WHERE section_id = 74 -- ORDER BY e.section_id
refused: permission denied for table sections
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 OR true ORDER BY
  e.section_id
rows: 1388; the first two: [(1, '2025-08', 'A'), (1, '2025-08', 'A')]
~~~
</details>

**(a)** The same injections reached the server, and PostgreSQL checked each statement against the privileges of the
role `portal`: `permission denied for table students` for the `UNION`, which reads a table the role cannot read, and
`permission denied for table sections` for the `UPDATE`, which the role may read but not change. The third input
asked only for tables the role reads, and it still returned 1,388 rows, every enrollment's grade. The role bounds
what an injection can reach; within those bounds, the injection still works.
<!-- #endregion -->

### Your part: a privilege too many

**(b)** Suppose the portal's role had been granted one privilege more. As the administrator, run
`GRANT INSERT ON enrollments TO portal`, and find, by a query, the full section of 2026-08 with the lowest
`section_id`; call it `s`. Through `my_grades(web, ...)`, send a second statement,
`INSERT INTO enrollments VALUES (1036, s, DATE '2026-08-20', NULL)`, with `s`'s number in it, and print `seats_left(s)`
before and after. Then, as the administrator, delete that row and take the privilege back with
`REVOKE INSERT ON enrollments FROM portal`.

**(c)** In the text cell: what does `"1036 OR true"` still read through `web`, and which fix of this lab stops it?

```python
# with engine.begin() as db:
#     db.execute(sqlalchemy.text("GRANT INSERT ON enrollments TO portal"))
#     s = db.execute(sqlalchemy.text("""
#         SELECT s.section_id FROM sections AS s
#         LEFT JOIN enrollments AS e ON e.section_id = s.section_id
#         WHERE s.term = '2026-08'
#         GROUP BY s.section_id, s.capacity
#         HAVING ____                               -- <- complete: no seat left
#         ORDER BY s.section_id LIMIT 1""")).scalar()
# print("full section:", s, " seats left:", seats_left(s))
# my_grades(web, f"1036; INSERT INTO enrollments "
#                f"VALUES (1036, {s}, DATE '2026-08-20', NULL) --")
# print("seats left:", seats_left(s))
# with engine.begin() as db:                         # the administrator undoes it
#     db.execute(sqlalchemy.text("DELETE FROM enrollments "
#                                "WHERE student_id = 1036 AND section_id = :s"),
#                {"s": s})
#     db.execute(sqlalchemy.text("REVOKE INSERT ON enrollments FROM portal"))
# print("after the undo:", seats_left(s))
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
with engine.begin() as db:
    db.execute(sqlalchemy.text("GRANT INSERT ON enrollments TO portal"))
    s = db.execute(sqlalchemy.text("""
        SELECT s.section_id FROM sections AS s
        LEFT JOIN enrollments AS e ON e.section_id = s.section_id
        WHERE s.term = '2026-08'
        GROUP BY s.section_id, s.capacity
        HAVING s.capacity - count(e.student_id) <= 0
        ORDER BY s.section_id LIMIT 1""")).scalar()
print("full section:", s, " seats left:", seats_left(s))
my_grades(web, f"1036; INSERT INTO enrollments "
               f"VALUES (1036, {s}, DATE '2026-08-20', NULL) --")
print("seats left:", seats_left(s))
with engine.begin() as db:                         # the administrator undoes it
    db.execute(sqlalchemy.text("DELETE FROM enrollments "
                               "WHERE student_id = 1036 AND section_id = :s"),
               {"s": s})
    db.execute(sqlalchemy.text("REVOKE INSERT ON enrollments FROM portal"))
print("after the undo:", seats_left(s))
~~~

~~~text
full section: 73  seats left: 0
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036; INSERT INTO enrollments
  VALUES (1036, 73, DATE '2026-08-20', NULL) -- ORDER BY e.section_id
no rows; the server answers INSERT 0 1
seats left: -1
after the undo: 0
~~~

**(b)** Section 73 was full, and the injected `INSERT` put student 1036 in it: `INSERT 0 1`, and the seats went from
0 to -1. No constraint refused the row: Lesson 8's rule of the last seat lives in Lesson 8's program, which counts
the enrollments with the section's row locked (`FOR UPDATE`), then sends its `INSERT`; this statement skips that
count. One privilege more, and the same grades page could enroll students in full sections.

**(c)** Every enrollment's grade, 1,388 rows: the role may read `enrollments`, and the page needs it to. The role
cannot tell student 1036's rows from the others'; parameters can, since Step 3's `my_grades_safe` refused that input.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: A class list

A professor's page lists the students of a section, sorted by a column the page chooses. Its function builds the SQL
from text, the section with no quotes and the sort as a name; the cell runs it on section 74, sorted by name.

```python
def section_roster(db, section, sort):
    """A professor's class list, sorted by the column the page chose."""
    return run(db, f"""
        SELECT st.student_id, st.name FROM enrollments AS e
        JOIN students AS st ON st.student_id = e.student_id
        WHERE e.section_id = {section} ORDER BY {sort}""")

section_roster(app, 74, "st.name")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
sent: SELECT st.student_id, st.name FROM enrollments AS e JOIN students AS st ON
  st.student_id = e.student_id WHERE e.section_id = 74 ORDER BY st.name
rows: 12; the first two: [(1011, 'Natalia Montalvo'), (1025, 'Ana Rivera')]
~~~
</details>

Section 74's 12 students; `run` shows the first two in text order, which here is the order of `student_id`.
<!-- #endregion -->

**(a)** On `app`: find an input for `section` that lists every enrollment's student, and a `sort` that also returns
every student's name and email, by a second statement. How many rows does each return?

**(b)** Write `section_roster_safe(db, section, sort)`: the section sent as a parameter (`%s`), the sort taken from a
fixed list, `SORTS = ["st.name", "st.student_id"]`, with `refused: not a column of the list` printed for any other
input. Run it on 74 by `st.name`, then on each of (a)'s inputs.

**Hint:** the section is a value, and the sort is a name. Step 3 has a function for each.

```python
# TODO: your code here
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
section_roster(app, "74 OR true", "st.name")
section_roster(app, 74, "st.name; SELECT name, email FROM students")

SORTS = ["st.name", "st.student_id"]

def section_roster_safe(db, section, sort):
    """The class list: the section as a value, the sort from a fixed list."""
    if sort not in SORTS:
        print("refused: not a column of the list")
        return None
    return run(db, f"""
        SELECT st.student_id, st.name FROM enrollments AS e
        JOIN students AS st ON st.student_id = e.student_id
        WHERE e.section_id = %s ORDER BY {sort}""", (section,))

section_roster_safe(app, 74, "st.name")
section_roster_safe(app, "74 OR true", "st.name")
section_roster_safe(app, 74, "st.name; SELECT name, email FROM students")
~~~

~~~text
sent: SELECT st.student_id, st.name FROM enrollments AS e JOIN students AS st ON
  st.student_id = e.student_id WHERE e.section_id = 74 OR true ORDER BY st.name
rows: 1388; the first two: [(1001, 'Daniel Cruz'), (1001, 'Daniel Cruz')]
sent: SELECT st.student_id, st.name FROM enrollments AS e JOIN students AS st ON
  st.student_id = e.student_id WHERE e.section_id = 74 ORDER BY st.name; SELECT
  name, email FROM students
rows: 300; the first two: [('Adriana Aponte', 'adriana.aponte@campus.example'),
  ('Adriana Figueroa', 'adriana.figueroa@campus.example')]
sent: SELECT st.student_id, st.name FROM enrollments AS e JOIN students AS st ON
  st.student_id = e.student_id WHERE e.section_id = 74 ORDER BY st.name
rows: 12; the first two: [(1011, 'Natalia Montalvo'), (1025, 'Ana Rivera')]
sent: SELECT st.student_id, st.name FROM enrollments AS e JOIN students AS st ON
  st.student_id = e.student_id WHERE e.section_id = '74 OR true' ORDER BY st.name
refused: invalid input syntax for type integer: "74 OR true"
refused: not a column of the list
~~~

**(a)** `74 OR true` makes the condition true on every row: 1,388 rows, one for each enrollment. The sort
`st.name; SELECT name, email FROM students` adds a second statement, and psycopg2 returns the last statement's rows:
300, every student's name and email, on a page that should show 12 names.

**(b)** 12 rows for 74, as before. `"74 OR true"`, sent as a value, is refused by the server, which cannot read it as
an integer; the second sort is not on the list, and the function refuses it before anything is sent.
</details>
<!-- #endregion -->

### Exercise 2: Three versions, three attacks

The portal now exists in three versions: built from text on the administrator's account (`app`), built from text on
the role `portal` (`web`), and with parameters on `portal`. The cell names the three attacks of this lab and the three
versions, and defines `trial(attack, version)`, which runs one attack on one version and returns the rows it got
(`None` when refused) and the seats left in 74; then the administrator puts 74's capacity back to 13.

```python
ATTACKS = {
    "every grade": (my_grades, my_grades_safe, "1036 OR true"),
    "names and emails": (course_info, course_info_safe,
                         "x' UNION SELECT name, email FROM students --"),
    "a capacity raised": (my_grades, my_grades_safe,
        "1036; UPDATE sections SET capacity = 40 WHERE section_id = 74 --"),
}
VERSIONS = {"1: text, administrator": (app, False),
            "2: text, portal": (web, False),
            "3: parameters, portal": (web, True)}

def trial(attack, version):
    """One attack on one version: the rows it got (None: refused), then
    the seats left in 74; the administrator then puts 74 back."""
    text_built, safe, value = ATTACKS[attack]
    db, with_parameters = VERSIONS[version]
    rows = (safe if with_parameters else text_built)(db, value)
    left = seats_left(74)
    with engine.begin() as admin_db:
        admin_db.execute(sqlalchemy.text(
            "UPDATE sections SET capacity = 13 WHERE section_id = 74"))
    return rows, left
```

**(a)** Run `trial` for each attack and each version, and print a table: the attack, the version, the rows it got
(or `refused`), and the seats left in 74. Start from 74's capacity as the Setup made it, 13.

**(b)** Is the role alone enough? Are parameters alone enough?

**(c)** If one fix fits in this week's work, which goes first, and why?

**(d)** The Setup gives the administrator's account the password `postgres`, in the install cell. Is that acceptable
here? Would it be on a server that others share?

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
with engine.begin() as db:                         # 74 as the Setup made it
    db.execute(sqlalchemy.text(
        "UPDATE sections SET capacity = 13 WHERE section_id = 74"))
results = []
for attack in ATTACKS:
    for version in VERSIONS:
        rows, left = trial(attack, version)
        got = "refused" if rows is None else len(rows)
        results.append((attack, version, got, left))
print()
print(f"{'attack':19}{'version':24}{'rows':>8}{'seats in 74':>13}")
for attack, version, got, left in results:
    print(f"{attack:19}{version:24}{got:>8}{left:>13}")
~~~

~~~text
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 OR true ORDER BY
  e.section_id
rows: 1388; the first two: [(1, '2025-08', 'A'), (1, '2025-08', 'A')]
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 OR true ORDER BY
  e.section_id
rows: 1388; the first two: [(1, '2025-08', 'A'), (1, '2025-08', 'A')]
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = '1036 OR true' ORDER BY
  e.section_id
refused: invalid input syntax for type integer: "1036 OR true"
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' UNION SELECT
  name, email FROM students --'
rows: 300; the first two: [('Adriana Aponte', 'adriana.aponte@campus.example'),
  ('Adriana Figueroa', 'adriana.figueroa@campus.example')]
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' UNION SELECT
  name, email FROM students --'
refused: permission denied for table students
sent: SELECT course_code, title FROM courses WHERE course_code = 'x'' UNION SELECT
  name, email FROM students --'
rows: 0; the first two: []
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036; UPDATE sections SET
  capacity = 40 WHERE section_id = 74 -- ORDER BY e.section_id
no rows; the server answers UPDATE 1
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036; UPDATE sections SET
  capacity = 40 WHERE section_id = 74 -- ORDER BY e.section_id
refused: permission denied for table sections
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = '1036; UPDATE sections SET
  capacity = 40 WHERE section_id = 74 --' ORDER BY e.section_id
refused: invalid input syntax for type integer: "1036; UPDATE sections SET capacity
  = 40 WHERE section_id = 74 --"

attack             version                     rows  seats in 74
every grade        1: text, administrator      1388            1
every grade        2: text, portal             1388            1
every grade        3: parameters, portal    refused            1
names and emails   1: text, administrator       300            1
names and emails   2: text, portal          refused            1
names and emails   3: parameters, portal          0            1
a capacity raised  1: text, administrator         0           28
a capacity raised  2: text, portal          refused            1
a capacity raised  3: parameters, portal    refused            1
~~~

**(a)** The lines `run` prints come first, then the table. Version 1 lost to all three attacks: every grade, every
student's name and email, and 74's capacity raised to 40, which left 28 seats. Version 2 refused the two attacks that
needed a privilege the role lacks, and still gave every grade. Version 3 refused two inputs as values that are not
integers and found no course for the third, and 74 kept its 1 seat each time.

**(b)** The role alone is not enough: in version 2 the `UNION` and the `UPDATE` were refused, but every grade was
still read, 1,388 rows, from a table the role must read. Parameters stopped all three attacks here, in version 3. The
role is still worth having: it bounds what a query that someone forgot to fix could do, as version 2 shows.

**(c)** Parameters first: grades are private, and in this portal they stop all three attacks; the role next, for the
query that a later change builds from text again.

**(d)** Here, yes: the server runs on this runtime only, takes connections from this machine only (its
`listen_addresses` is `localhost`), ends with the session, and holds invented data. On a server that others share,
no: anyone who reads the notebook would have the administrator's account. There the password would come from the
environment, as the portal's does in Step 4.
</details>
<!-- #endregion -->

## Summary

- An input written into the SQL's text can end it: a quote closes the code's text, `--` drops what follows, `OR true`
  keeps every row, `UNION SELECT` reads another table, and a `;` adds a statement that changes one. The server runs it
  all with the rights of the account the program connected as.
- A parameter sends an input as a value: psycopg2 writes it into the SQL as one literal, and an input that is not a
  valid value of its column is refused. Only values can be parameters: a name the input chooses comes from a fixed
  list in the program.
- The credentials stay out of the code and its outputs: in a `.env` file that `.gitignore` keeps out of the
  repository, read into the environment, and given to the connection by parts, or in a connection string with the
  password percent-encoded.
- A role with only the privileges its job needs turns some injections into refusals, but not one that reads what the
  role may read. Each fix stops a different thing: [section 4 of the concept page](l22_concept_data_security.qmd#c4-role)
  says how to choose them, and [Exercise 7 of the exercise page](l22_exercises_data_security.qmd#exercise-7-advanced)
  judges a clinic's application with them.
- Lesson 23 goes on from the connection: connection pools, and the data access layer of an application.

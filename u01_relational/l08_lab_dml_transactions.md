---
title: "Lab: Changing Data in PostgreSQL: INSERT, UPDATE, DELETE and Transactions"
unit: "I"
lesson: 8
type: lab
runtime: colab
tags: [PostgreSQL, INSERT, UPDATE, DELETE, transactions, BEGIN, COMMIT, ROLLBACK, sessions, locks, FOR UPDATE, SQL, university]
difficulty: introductory
duration: "80 mins"
---

# Lab: Changing Data in PostgreSQL: INSERT, UPDATE, DELETE and Transactions

**Goal:** add, change and delete rows of the university's tables in PostgreSQL, read what the server answers to
each change, group changes into transactions, and run two sessions at once until two students take the last seat of
a section, then stop that with a lock. This lab goes with the concept page
[Changing Data in PostgreSQL: INSERT, UPDATE, DELETE and Transactions](l08_concept_dml_transactions.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 adds rows, Step 2 changes and deletes them, Step 3 opens a transaction and reads it from two sessions, Step 4 has a statement refused inside a transaction, Step 5 gives the last seat of a section twice and then locks it, and the three exercises of *Your Turn* replace a professor, load a term's enrollments and raise one capacity from two sessions. Before each cell that sends statements, write in a text cell what you expect PostgreSQL to answer to each one. Then run it. The tables live in a server, not in the notebook: they keep your changes after a restart of the runtime, and Setup drops and loads them again, so running the lab from the top starts it over.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u01_relational/l08_lab_dml_transactions.ipynb)

## Setup

The first cell installs `jupysql` and the PostgreSQL server, starts the server and gives its user a password, as in
Lesson 7. It runs once per Colab runtime.

```python
%pip install -q jupysql==0.11.1
!apt-get -y -qq install postgresql > /dev/null 2>&1
!service postgresql start > /dev/null
!sudo -u postgres psql -q -c "ALTER USER postgres PASSWORD 'postgres';"
```

The next cell connects the notebook to the server under the name `uni`: a `%%sql uni` cell reads the tables through
that connection, as in Lesson 7.

```python
%%capture
import textwrap
from pathlib import Path

import psycopg2
import requests
import sqlalchemy

engine = sqlalchemy.create_engine(
    "postgresql+psycopg2://postgres:postgres@localhost/postgres")
%load_ext sql
%config SqlMagic.feedback = 0
%config SqlMagic.displaycon = False
%sql postgresql+psycopg2://postgres:postgres@localhost/postgres --alias uni
```

Four helpers. `show_error` is Lesson 7's: it tries a statement, prints `accepted` or the first line of the refusal,
and undoes it either way, so the tables stay as they were. `load` copies one of the university's files into its
table. The two new ones are for this lesson:

- `session()` opens a client of its own, a new connection to the server. A session is one client's connection: each
  statement it sends is a transaction of its own, committed when it ends, until the session sends `BEGIN`.
- `send(session, sql)` sends one statement from a session and prints PostgreSQL's answer: a command tag such as
  `INSERT 0 1`, the rows of a query one line each, or the first line of a refusal.

```python
def show_error(sql):
    """Try a statement, print what the database says, and undo it."""
    with engine.connect() as db:
        try:
            db.execute(sqlalchemy.text(sql))
            print("accepted")
        except sqlalchemy.exc.DBAPIError as error:
            print(textwrap.fill(str(error.orig).splitlines()[0], 84))
        finally:
            db.rollback()

FOLDER = Path("data/university")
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
        db.execute(sqlalchemy.text(f"COPY {name} FROM '{path}' (FORMAT csv, HEADER)"))
        n = db.execute(sqlalchemy.text(f"SELECT COUNT(*) FROM {name}")).scalar()
    print(f"{name:15} {n} rows accepted")

def session():
    """A new client of the server: each statement it sends is committed alone,
    until it sends BEGIN."""
    db = psycopg2.connect("postgresql://postgres:postgres@localhost/postgres")
    db.autocommit = True
    return db

def send(session, sql):
    """Send one statement from a session and print PostgreSQL's answer."""
    with session.cursor() as cur:
        try:
            cur.execute(sql)
        except psycopg2.Error as error:
            print(textwrap.fill(str(error).splitlines()[0], 84))
            return
        if cur.description:                # a query: its rows
            for row in cur.fetchall():
                print(*row)
        else:                              # a change: its command tag
            print(cur.statusmessage)
```

Two sessions, `ana` and `luis`, as two clerks of the registrar would have, each at a computer of its own. The last two
lines give each one an alias, so that a `%%sql ana` cell reads the tables through `ana`'s session, and `%%sql luis`
through `luis`'s.

Every change of this lab goes through `send`, and `BEGIN` too: `jupysql` refuses a `%%sql` cell that starts with
`BEGIN`, with the message "JupySQL does not support transactions". One more rule: once PostgreSQL has refused a
statement inside a session's transaction, use only `send` in that session until the transaction ends. A `%%sql` cell
there would stop the notebook.

```python
ana = session()
luis = session()
%sql ana --alias ana
%sql luis --alias luis
```

The server keeps its tables from one run to the next, and this lab changes rows for real. So this cell drops the
tables, Lesson 7's `chairs` among them, and makes Lesson 7's definitions again.

```python
%%sql uni
DROP TABLE IF EXISTS chairs, student_phones, enrollments, sections, students,
    courses, professors, departments;
CREATE TABLE departments (
    dept_id  INTEGER PRIMARY KEY,
    name     VARCHAR(40) NOT NULL UNIQUE,
    building VARCHAR(40) NOT NULL
);
CREATE TABLE professors (
    emp_id  INTEGER PRIMARY KEY,
    name    VARCHAR(60) NOT NULL,
    dept_id INTEGER NOT NULL,
    FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
);
CREATE TABLE courses (
    course_code VARCHAR(8) PRIMARY KEY,
    title       VARCHAR(60) NOT NULL,
    credits     INTEGER NOT NULL CHECK (credits >= 1 AND credits <= 6),
    prereq_code VARCHAR(8),
    FOREIGN KEY (prereq_code) REFERENCES courses (course_code),
    CONSTRAINT not_its_own_prereq CHECK (prereq_code <> course_code)
);
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name       VARCHAR(60) NOT NULL,
    email      VARCHAR(60) UNIQUE,
    dob        DATE NOT NULL
);
CREATE TABLE sections (
    section_id  INTEGER PRIMARY KEY,
    course_code VARCHAR(8) NOT NULL,
    term        VARCHAR(7) NOT NULL,
    emp_id      INTEGER,
    capacity    INTEGER NOT NULL CHECK (capacity > 0),
    FOREIGN KEY (course_code) REFERENCES courses (course_code),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id) ON DELETE SET NULL
);
CREATE TABLE enrollments (
    student_id  INTEGER,
    section_id  INTEGER,
    enrolled_on DATE NOT NULL,
    grade       VARCHAR(1) CHECK (grade IN ('A', 'B', 'C', 'D', 'F')),
    PRIMARY KEY (student_id, section_id),
    FOREIGN KEY (student_id) REFERENCES students (student_id),
    FOREIGN KEY (section_id) REFERENCES sections (section_id)
);
CREATE TABLE student_phones (
    student_id   INTEGER,
    phone_number VARCHAR(12),
    phone_type   VARCHAR(6) NOT NULL CHECK (phone_type IN ('home', 'mobile')),
    PRIMARY KEY (student_id, phone_number),
    FOREIGN KEY (student_id) REFERENCES students (student_id) ON DELETE CASCADE
)
```

The last cell of Setup loads Lesson 2's seven files.

```python
for name in ["departments", "professors", "courses", "students", "sections",
             "enrollments", "student_phones"]:
    load(name)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
departments     6 rows accepted
professors      24 rows accepted
courses         24 rows accepted
students        300 rows accepted
sections        90 rows accepted
enrollments     1388 rows accepted
student_phones  149 rows accepted
~~~
</details>

Every row of the seven files is in its table. Each Step below starts from the rows the one before leaves.
<!-- #endregion -->

## Step 1: Adding rows

A new student, Lucia Ortiz, joins the university. `ana` sends the `INSERT`, naming the three columns it gives; the
e-mail is not named.

```python
send(ana, "INSERT INTO students (student_id, name, dob) "
          "VALUES (1301, 'Lucia Ortiz', '2006-02-14')")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
INSERT 0 1
~~~
</details>

PostgreSQL's answer is a command tag: `INSERT`, then two numbers, and the last one counts the rows added. Here, one.
<!-- #endregion -->

The connection `uni` is another session. It reads Lucia's row:

```python
%%sql uni
SELECT * FROM students WHERE student_id = 1301
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+-------------+-------+------------+
| student_id |     name    | email |    dob     |
+------------+-------------+-------+------------+
|    1301    | Lucia Ortiz |  None | 2006-02-14 |
+------------+-------------+-------+------------+
~~~
</details>

`uni` sees the new row: `ana` sent no `BEGIN`, so her `INSERT` was a transaction of its own, committed when it ended.
The e-mail, which the `INSERT` did not name, is `NULL`, which `jupysql` shows as `None`.
<!-- #endregion -->

The university opens the term `2027-01` with the same sections as `2026-08`. An `INSERT` can take its rows from a query
instead of a list of values: each section of `2026-08` gives a new one, with 100 added to its id and the new term.

```python
send(ana, "INSERT INTO sections (section_id, course_code, term, emp_id, capacity) "
          "SELECT section_id + 100, course_code, '2027-01', emp_id, capacity "
          "FROM sections WHERE term = '2026-08'")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
INSERT 0 30
~~~
</details>
<!-- #endregion -->

```python
%%sql uni
SELECT term, COUNT(*) AS n FROM sections GROUP BY term ORDER BY term
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---------+----+
|   term  | n  |
+---------+----+
| 2025-08 | 30 |
| 2026-01 | 30 |
| 2026-08 | 30 |
| 2027-01 | 30 |
+---------+----+
~~~
</details>

Thirty rows added, one for each section of `2026-08`, and the new term has 30 sections like the others. Section 174
is section 74's copy, and section 161 is section 61's.
<!-- #endregion -->

### Your part: four rows to try, then two enrollments

**(a)** Before you run the next cell, write for each of its four statements, in order, accepted or refused, and by
which rule.

```python
show_error("INSERT INTO students (student_id, name, dob) "
           "VALUES (1302, 'Noemi Rivas', '2005-09-30'), (1303, 'Ivan Mercado', '2005-02-30')")
show_error("INSERT INTO students (student_id, name) VALUES (1302, 'Noemi Rivas')")
show_error("INSERT INTO students (name, student_id, dob) "
           "VALUES ('Noemi Rivas', 1302, '2005-09-30')")
show_error("INSERT INTO enrollments (student_id, section_id) VALUES (1301, 174)")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
date/time field value out of range: "2005-02-30"
null value in column "dob" of relation "students" violates not-null constraint
accepted
null value in column "enrolled_on" of relation "enrollments" violates not-null
constraint
~~~
</details>

1. Refused by the type `DATE`: date/time field value out of range, since there is no 30 February. The statement is
   refused whole, so it adds neither student, Noemi included.
2. Refused by `NOT NULL` on `dob`: a column the `INSERT` does not name gets its default, and no column of
   `students` has a `DEFAULT`, so `dob` gets `NULL`, and `dob` may not be missing.
3. Accepted: the columns are named in another order, and the values follow that order.
4. Refused by `NOT NULL` on `enrolled_on`: the date of the enrollment is missing.

`show_error` undid the third one, so Noemi Rivas is not in the table.
<!-- #endregion -->

**(b)** Write one `INSERT` that enrolls Lucia, student 1301, in sections 161 and 174 on 2026-12-01, naming the three
columns it gives, and send it from `ana`. Uncomment the cell and fill the blanks.

```python
# send(ana, "INSERT INTO enrollments (____) "
#           "VALUES ____")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1301, 161, '2026-12-01'), (1301, 174, '2026-12-01')")
~~~

~~~text
INSERT 0 2
~~~

One statement, two rows, and the tag counts both.
</details>
<!-- #endregion -->

Before going on, run the next cell, whatever yours did. It deletes Lucia's enrollments, if any, and makes the two of
(b). If your `INSERT` ran, its first line says `DELETE 2`; if not, `DELETE 0`.

```python
send(ana, "DELETE FROM enrollments WHERE student_id = 1301")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1301, 161, '2026-12-01'), (1301, 174, '2026-12-01')")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
DELETE 0
INSERT 0 2
~~~
</details>
<!-- #endregion -->

```python
%%sql uni
SELECT * FROM enrollments WHERE student_id = 1301 ORDER BY section_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+------------+-------------+-------+
| student_id | section_id | enrolled_on | grade |
+------------+------------+-------------+-------+
|    1301    |    161     |  2026-12-01 |  None |
|    1301    |    174     |  2026-12-01 |  None |
+------------+------------+-------------+-------+
~~~
</details>

Lucia has her two enrollments, and both grades are `NULL`: the `INSERT` did not name `grade`.
<!-- #endregion -->

## Step 2: Changing and deleting rows

Which sections of the new term have no professor yet?

```python
%%sql uni
SELECT section_id, course_code FROM sections
WHERE term = '2027-01' AND emp_id IS NULL ORDER BY section_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+-------------+
| section_id | course_code |
+------------+-------------+
|    167     |   CHEM3101  |
|    170     |   COMP1101  |
|    186     |   MATH3201  |
|    187     |   PHYS1101  |
+------------+-------------+
~~~
</details>
<!-- #endregion -->

Professor 102 takes section 186. The `WHERE` names the section by its key, so it can pick one row at most.

```python
send(ana, "UPDATE sections SET emp_id = 102 WHERE section_id = 186")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
UPDATE 1
~~~
</details>

`UPDATE 1`: the tag counts the rows the `UPDATE` changed. Section 186 has a professor now, and three sections of
`2027-01` have none.
<!-- #endregion -->

### Your part: a raise, a deletion, and one refused

**(a)** Every section of `2027-01` gets two more seats, except those of professor 113. Step 1 showed that the term has
30 sections. Count those of professor 113 and those with no professor: uncomment the cell and fill the blank.

```python
# %%sql uni
# SELECT emp_id, COUNT(*) AS n FROM sections
# WHERE term = '2027-01' AND (emp_id = 113 OR ____)
# GROUP BY emp_id ORDER BY emp_id
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql uni
SELECT emp_id, COUNT(*) AS n FROM sections
WHERE term = '2027-01' AND (emp_id = 113 OR emp_id IS NULL)
GROUP BY emp_id ORDER BY emp_id
~~~

~~~text
+--------+---+
| emp_id | n |
+--------+---+
|  113   | 1 |
|  None  | 3 |
+--------+---+
~~~

Of the 30 sections, 1 is professor 113's and 3 have no professor.
</details>
<!-- #endregion -->

Then predict the tag of this `UPDATE`, and run it.

```python
send(ana, "UPDATE sections SET capacity = capacity + 2 "
          "WHERE term = '2027-01' AND emp_id <> 113")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
UPDATE 26
~~~
</details>

26 rows, not 29: the three sections with no professor are not touched either. For them `emp_id <> 113` compares
`NULL` with 113, which is not true, so the `WHERE` does not pick them. Thirty sections, less professor 113's one,
less those three, leaves 26.
<!-- #endregion -->

**(b)** Lucia leaves section 161 and keeps 174. Write the `DELETE`, but first the `SELECT` with the same `WHERE`, to see
the rows it picks; then send the `DELETE` from `ana`.

```python
# %%sql uni
# SELECT student_id, section_id FROM enrollments
# WHERE ____ ORDER BY section_id
```

```python
# send(ana, "DELETE FROM enrollments WHERE ____")
```

What would `WHERE student_id = 1301` alone have done?

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql uni
SELECT student_id, section_id FROM enrollments
WHERE student_id = 1301 AND section_id = 161 ORDER BY section_id
~~~

~~~text
+------------+------------+
| student_id | section_id |
+------------+------------+
|    1301    |    161     |
+------------+------------+
~~~

~~~python
send(ana, "DELETE FROM enrollments WHERE student_id = 1301 AND section_id = 161")
~~~

~~~text
DELETE 1
~~~

With `WHERE student_id = 1301` alone, the `SELECT` first shows two rows:

~~~text
+------------+------------+
| student_id | section_id |
+------------+------------+
|    1301    |    161     |
|    1301    |    174     |
+------------+------------+
~~~

and the `DELETE` would answer `DELETE 2`, taking 174 with 161. The `SELECT` shows that before anything is deleted.
</details>
<!-- #endregion -->

Before going on, run the next cell, whatever yours did. It leaves Lucia in section 174 only. If your `DELETE` ran, its
first line says `DELETE 1`; if not, `DELETE 2`.

```python
send(ana, "DELETE FROM enrollments WHERE student_id = 1301")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1301, 174, '2026-12-01')")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
DELETE 2
INSERT 0 1
~~~
</details>
<!-- #endregion -->

**(c)** Predict, then run: can the sections of `2027-01` be deleted?

```python
show_error("DELETE FROM sections WHERE term = '2027-01'")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
update or delete on table "sections" violates foreign key constraint
"enrollments_section_id_fkey" on table "enrollments"
~~~
</details>

Refused by `enrollments_section_id_fkey`: Lucia's enrollment in section 174 points to one of them, and Lesson 7's
foreign key refuses to delete a row that another row points to. The statement is refused whole: no section of the
term is deleted, not even those that no enrollment points to.
<!-- #endregion -->

## Step 3: One transaction, two sessions

Student 1036 moves from section 62 to section 63.

```python
%%sql uni
SELECT student_id, name FROM students WHERE student_id = 1036
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+-------------+
| student_id |     name    |
+------------+-------------+
|    1036    | Daniel Lugo |
+------------+-------------+
~~~
</details>
<!-- #endregion -->

A move is two changes, a `DELETE` and an `INSERT`, and both must happen or neither. `ana` sends them inside one
transaction: `BEGIN` opens it, and nothing is committed until her `COMMIT`.

```python
send(ana, "BEGIN")
send(ana, "DELETE FROM enrollments WHERE student_id = 1036 AND section_id = 62")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1036, 63, '2026-07-31')")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
BEGIN
DELETE 1
INSERT 0 1
~~~
</details>
<!-- #endregion -->

Before her `COMMIT`, each session reads Daniel's sections 62 and 63. First `ana`:

```python
%%sql ana
SELECT section_id FROM enrollments
WHERE student_id = 1036 AND section_id IN (62, 63) ORDER BY section_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+
| section_id |
+------------+
|     63     |
+------------+
~~~
</details>
<!-- #endregion -->

Then `luis`:

```python
%%sql luis
SELECT section_id FROM enrollments
WHERE student_id = 1036 AND section_id IN (62, 63) ORDER BY section_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+
| section_id |
+------------+
|     62     |
+------------+
~~~
</details>

`ana` reads her own changes: Daniel is in 63. `luis` reads only what is committed, and nothing of `ana`'s transaction
is yet: for him Daniel is still in 62.
<!-- #endregion -->

```python
send(ana, "COMMIT")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
COMMIT
~~~
</details>
<!-- #endregion -->

```python
%%sql luis
SELECT section_id FROM enrollments
WHERE student_id = 1036 AND section_id IN (62, 63) ORDER BY section_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+
| section_id |
+------------+
|     63     |
+------------+
~~~
</details>

After the `COMMIT`, `luis` reads both changes at once: Daniel in 63 and no longer in 62. At no moment did `luis` read
him in both sections, or in neither, at either of his two reads.
<!-- #endregion -->

### Your part: a ROLLBACK, and a count that changes

**(a)** Predict each answer, then uncomment the cell, fill the blanks and run it. `ana` opens a transaction, deletes
every enrollment of section 86, and counts them; `luis` counts them; `ana` undoes her transaction and counts again.

```python
# send(ana, "BEGIN")
# send(ana, "DELETE FROM enrollments WHERE section_id = 86")
# send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 86")
# send(luis, ____)
# send(ana, ____)
# send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 86")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
send(ana, "BEGIN")
send(ana, "DELETE FROM enrollments WHERE section_id = 86")
send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 86")
send(luis, "SELECT COUNT(*) FROM enrollments WHERE section_id = 86")
send(ana, "ROLLBACK")
send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 86")
~~~

~~~text
BEGIN
DELETE 16
0
16
ROLLBACK
16
~~~

Inside her transaction `ana` reads 0 rows; `luis` still reads the 16, since nothing was committed. `ROLLBACK` undoes
the 16 deletions, and the section has its 16 enrollments again.
</details>
<!-- #endregion -->

**(b)** This time `luis` opens a transaction and counts the enrollments of section 81 twice. Between his two counts,
`ana`, with no `BEGIN`, enrolls Lucia in section 81. Predict the five answers, then run the cell. Why do his two
counts differ?

```python
send(luis, "BEGIN")
send(luis, "SELECT COUNT(*) FROM enrollments WHERE section_id = 81")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1301, 81, '2026-07-31')")
send(luis, "SELECT COUNT(*) FROM enrollments WHERE section_id = 81")
send(luis, "COMMIT")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
BEGIN
15
INSERT 0 1
16
COMMIT
~~~
</details>

<details><summary>Answer</summary>

In PostgreSQL's default level, read committed, each statement reads what was committed when it began, and the
changes of its own transaction, even inside a transaction. `ana` sent no `BEGIN`, so her `INSERT` was committed when it ended: `luis`'s first count began before it
and reads 15, his second began after it and reads 16. His `BEGIN` does not freeze what he reads.
</details>
<!-- #endregion -->

## Step 4: A refused statement inside a transaction

Student 1027 moves from section 65 to section 66.

```python
%%sql uni
SELECT student_id, name FROM students WHERE student_id = 1027
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+--------------+
| student_id |     name     |
+------------+--------------+
|    1027    | Karla Vargas |
+------------+--------------+
~~~
</details>
<!-- #endregion -->

`ana` sends the move in a transaction, but the new section is typed 666, and there is no section 666. Predict each
of the five answers, then run the cell.

```python
send(ana, "BEGIN")
send(ana, "DELETE FROM enrollments WHERE student_id = 1027 AND section_id = 65")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1027, 666, '2026-07-31')")
send(ana, "SELECT COUNT(*) FROM enrollments WHERE student_id = 1027")
send(ana, "COMMIT")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
BEGIN
DELETE 1
insert or update on table "enrollments" violates foreign key constraint
"enrollments_section_id_fkey"
current transaction is aborted, commands ignored until end of transaction block
ROLLBACK
~~~
</details>

The `INSERT` is refused by `enrollments_section_id_fkey`. From then on the transaction is aborted: PostgreSQL refuses
every statement of it, even a `SELECT`, with "current transaction is aborted, commands ignored until end of
transaction block". The `COMMIT` answers `ROLLBACK`: nothing of the transaction is kept, the `DELETE` included.
<!-- #endregion -->

```python
%%sql ana
SELECT section_id FROM enrollments
WHERE student_id = 1027 AND section_id IN (65, 66) ORDER BY section_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+
| section_id |
+------------+
|     65     |
+------------+
~~~
</details>

Karla is still in section 65, as before the transaction.
<!-- #endregion -->

### Your part: the same move with no BEGIN

**(a)** Predict, then uncomment and run: the same `DELETE` and the same `INSERT`, with no `BEGIN`. Then count Karla's
enrollments in sections 65 and 66.

```python
# send(ana, "DELETE FROM enrollments WHERE student_id = 1027 AND section_id = 65")
# send(ana, ____)    # the same INSERT, section 666
```

```python
# %%sql ana
# SELECT COUNT(*) AS n FROM enrollments
# WHERE student_id = 1027 AND section_id IN (65, 66)
```

**(b)** Write the `INSERT` that finishes the move, naming its columns, and send it from `ana`.

```python
# send(ana, "INSERT INTO enrollments (____) VALUES (____)")
```

**(c)** Which of the two ways would you want a program to use, and why?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
send(ana, "DELETE FROM enrollments WHERE student_id = 1027 AND section_id = 65")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1027, 666, '2026-07-31')")
~~~

~~~text
DELETE 1
insert or update on table "enrollments" violates foreign key constraint
"enrollments_section_id_fkey"
~~~

~~~python
%%sql ana
SELECT COUNT(*) AS n FROM enrollments
WHERE student_id = 1027 AND section_id IN (65, 66)
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

Each statement was a transaction of its own: the `DELETE` was committed when it ended, and the refusal of the
`INSERT` could not undo it. Karla lost her seat in 65 and has none in 66.

**(b)**

~~~python
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1027, 66, '2026-07-31')")
~~~

~~~text
INSERT 0 1
~~~

**(c)** The transaction. A move is all or none: when a statement of it is refused, the transaction keeps nothing and
Karla keeps her seat in 65. With no `BEGIN`, a refusal leaves half of the move done, and the half here is the
student's lost seat.
</details>
<!-- #endregion -->

## Step 5: The last seat

Section 74: its course, term and capacity, then its enrollments.

```python
%%sql uni
SELECT course_code, term, capacity FROM sections WHERE section_id = 74
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------------+---------+----------+
| course_code |   term  | capacity |
+-------------+---------+----------+
|   COMP3201  | 2026-08 |    13    |
+-------------+---------+----------+
~~~
</details>
<!-- #endregion -->

```python
%%sql uni
SELECT COUNT(*) FROM enrollments WHERE section_id = 74
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------+
| count |
+-------+
|   12  |
+-------+
~~~
</details>

Thirteen seats and twelve enrollments: one seat left.
<!-- #endregion -->

Two students want it:

```python
%%sql uni
SELECT student_id, name FROM students WHERE student_id IN (1045, 1075) ORDER BY student_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+--------------+
| student_id |     name     |
+------------+--------------+
|    1045    |  Ana Torres  |
|    1075    | Luis Cabrera |
+------------+--------------+
~~~
</details>
<!-- #endregion -->

The program that enrolls students does what Lesson 7 left to it: it counts the section's enrollments and inserts the
new one only if the count is below the capacity, both in one transaction. `ana` enrolls Ana Torres, 1045, and `luis`
enrolls Luis Cabrera, 1075, at the same time. Predict the nine answers, then run the cell.

```python
send(ana, "BEGIN")
send(luis, "BEGIN")
send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
send(luis, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1045, 74, '2026-07-31')")
send(luis, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
           "VALUES (1075, 74, '2026-07-31')")
send(ana, "COMMIT")
send(luis, "COMMIT")
send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
BEGIN
BEGIN
12
12
INSERT 0 1
INSERT 0 1
COMMIT
COMMIT
14
~~~
</details>

Both counts read 12, below the 13 seats, so each program inserts. Both `INSERT`s are accepted and both transactions
commit: section 74 now has 14 enrollments for 13 seats. No constraint of the tables counts enrollments, so nothing
refused the second one.
<!-- #endregion -->

### Your part: why, an undo, and a lock

**(a)** Why did both get the seat, though each program counted inside a transaction?

<!-- #region -->
<details><summary>Answer</summary>

Each count read the 12 committed enrollments: `ana`'s count ran before `luis`'s `INSERT` was committed, and `luis`'s
before `ana`'s. A transaction makes its own changes all or none; it does not stop another session from counting the
same rows and inserting at the same time.
</details>
<!-- #endregion -->

**(b)** Write the `DELETE` that takes both enrollments out of section 74, with `IN`, and send it from `ana`.

```python
# send(ana, "DELETE FROM enrollments WHERE section_id = 74 AND ____")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
send(ana, "DELETE FROM enrollments WHERE section_id = 74 AND student_id IN (1045, 1075)")
~~~

~~~text
DELETE 2
~~~
</details>
<!-- #endregion -->

Before going on, run the next cell, whatever yours did: `DELETE 2` if your `DELETE` did not run, `DELETE 0` if it did.

```python
send(ana, "DELETE FROM enrollments WHERE section_id = 74 AND student_id IN (1045, 1075)")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
DELETE 2
~~~
</details>

Section 74 is back to 12 enrollments, one seat left.
<!-- #endregion -->

**(c)** Now each program locks the section's row first: `SELECT ... FOR UPDATE` reads the row and locks it until the
end of the transaction, and another session's lock on the same row must wait for that end. `luis` sends his first lock
with `NOWAIT`, which asks PostgreSQL to refuse it at once instead of waiting. Ana Torres is enrolled again. Uncomment
the cell, fill the three blanks: `luis`'s two locks (the fourth line, with `NOWAIT`; the tenth, without) and `ana`'s
count (the sixth). Predict the twelve answers, then run it.

```python
# send(ana, "BEGIN")
# send(ana, "SELECT capacity FROM sections WHERE section_id = 74 FOR UPDATE")
# send(luis, "BEGIN")
# send(luis, ____)
# send(luis, "ROLLBACK")
# send(ana, ____)
# send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
#           "VALUES (1045, 74, '2026-07-31')")
# send(ana, "COMMIT")
# send(luis, "BEGIN")
# send(luis, ____)
# send(luis, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
# send(luis, "ROLLBACK")
```

**(d)** Without `NOWAIT`, what would `luis`'s first lock have done?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(c)**

~~~python
send(ana, "BEGIN")
send(ana, "SELECT capacity FROM sections WHERE section_id = 74 FOR UPDATE")
send(luis, "BEGIN")
send(luis, "SELECT capacity FROM sections WHERE section_id = 74 FOR UPDATE NOWAIT")
send(luis, "ROLLBACK")
send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1045, 74, '2026-07-31')")
send(ana, "COMMIT")
send(luis, "BEGIN")
send(luis, "SELECT capacity FROM sections WHERE section_id = 74 FOR UPDATE")
send(luis, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
send(luis, "ROLLBACK")
~~~

~~~text
BEGIN
13
BEGIN
could not obtain lock on row in relation "sections"
ROLLBACK
12
INSERT 0 1
COMMIT
BEGIN
13
13
ROLLBACK
~~~

`ana` holds the lock on section 74's row, so `luis`'s lock is refused: could not obtain lock on row in relation
"sections". His transaction is aborted, and he ends it with `ROLLBACK`. `ana` counts 12, inserts and commits, and her
`COMMIT` lets the lock go. `luis` locks again and counts 13, the capacity: the section is full, and he ends his
transaction without inserting. Section 74 has 13 enrollments for its 13 seats.

**(d)** It would have waited for `ana`'s `COMMIT`, then locked the row, read the capacity 13, and counted 13. In this
notebook the cell would have stopped there for good: `ana`'s `COMMIT` is a later line of the same cell, which never
runs while `luis` waits. Part 3 of the concept page draws that wait as a timeline.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: A professor leaves

Professor 108 leaves the university, and professor 102 takes his sections of `2027-01`.

```python
%%sql uni
SELECT emp_id, name FROM professors WHERE emp_id IN (108, 102) ORDER BY emp_id DESC
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+--------+----------------+
| emp_id |      name      |
+--------+----------------+
|  108   | Fernando Matos |
|  102   | Miguel Rosario |
+--------+----------------+
~~~
</details>
<!-- #endregion -->

**(a)** From `ana`, inside `BEGIN` ... `ROLLBACK`, predict and then send: the `DELETE` of professor 108's row; the
`UPDATE` that gives his sections of `2027-01` to professor 102; a count of the sections with no professor. What went
wrong?

**(b)** Write the two changes in the right order, as one transaction that commits. Before it and after it, count four
things: professor 108's sections of `2027-01`, his sections of earlier terms, the sections of `2027-01` of professor 102,
and the sections with no professor.

**(c)** Must the two changes be one transaction?

```python
# TODO: (a) five sends; (b) the counts, the transaction, the counts again
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
send(ana, "BEGIN")
send(ana, "DELETE FROM professors WHERE emp_id = 108")
send(ana, "UPDATE sections SET emp_id = 102 WHERE emp_id = 108 AND term = '2027-01'")
send(ana, "SELECT COUNT(*) FROM sections WHERE emp_id IS NULL")
send(ana, "ROLLBACK")
~~~

~~~text
BEGIN
DELETE 1
UPDATE 0
9
ROLLBACK
~~~

The `UPDATE` changed no row. The foreign key from `sections` to `professors` says `ON DELETE SET NULL` (Lesson 7), so
the `DELETE` had already set `emp_id` to `NULL` in his sections: no section had `emp_id = 108` any more. The sections
with no professor went from 7 to 9, his two among them. The `ROLLBACK` undid it all.

**(b)**

~~~python
send(ana, "SELECT COUNT(*) FROM sections WHERE emp_id = 108 AND term = '2027-01'")
send(ana, "SELECT COUNT(*) FROM sections WHERE emp_id = 108 AND term <> '2027-01'")
send(ana, "SELECT COUNT(*) FROM sections WHERE emp_id = 102 AND term = '2027-01'")
send(ana, "SELECT COUNT(*) FROM sections WHERE emp_id IS NULL")
~~~

~~~text
1
1
3
7
~~~

~~~python
send(ana, "BEGIN")
send(ana, "UPDATE sections SET emp_id = 102 WHERE emp_id = 108 AND term = '2027-01'")
send(ana, "DELETE FROM professors WHERE emp_id = 108")
send(ana, "COMMIT")
~~~

~~~text
BEGIN
UPDATE 1
DELETE 1
COMMIT
~~~

The same four counts after it:

~~~text
0
0
4
8
~~~

His section of `2027-01`, section 183, went to professor 102 before his row was deleted. His section of an earlier
term has no professor now: the foreign key set its `emp_id` to `NULL`.

**(c)** Yes. If the `UPDATE` failed or were never sent, the `DELETE` must not happen, or section 183 loses its
professor. As written, neither statement is refused, so the transaction changes nothing here; it matters when one is.
Say the `UPDATE` had 1020 typed for 102:

~~~
UPDATE sections SET emp_id = 1020 WHERE emp_id = 108 AND term = '2027-01'
~~~

With no `BEGIN`, the `UPDATE` is refused by `sections_emp_id_fkey`, the
`DELETE` still answers `DELETE 1`, and section 183 is left with `NULL`. In a transaction the answers are `BEGIN`, a
refusal, a refusal, `ROLLBACK`, and section 183 still has professor 108.
</details>
<!-- #endregion -->

### Exercise 2: The new term's enrollments, all or none

The registrar sends these six enrollments for `2027-01`:

~~~
INSERT INTO enrollments (student_id, section_id, enrolled_on)
VALUES (1290, 161, '2026-12-02')
INSERT INTO enrollments (student_id, section_id, enrolled_on)
VALUES (1291, 162, '2026-12-02')
INSERT INTO enrollments (student_id, section_id, enrolled_on)
VALUES (1292, 163, '2026-12-02')
INSERT INTO enrollments (student_id, section_id, enrolled_on)
VALUES (1293, 999, '2026-12-02')
INSERT INTO enrollments (student_id, section_id, enrolled_on)
VALUES (1294, 165, '2026-12-02')
INSERT INTO enrollments (student_id, section_id, enrolled_on)
VALUES (1295, 166, '2026-12-02')
~~~

**(a)** Predict each answer, then send the six from `ana` between `BEGIN` and `COMMIT`. Before and after, count the
enrollments of `2027-01`.

**(b)** The fourth should say section 164. Correct it, keeping the same form with the columns named, and send the six
again in a transaction.

**(c)** Answer in words, since it cannot run after (b): had the six of (a) been sent with no `BEGIN`, what would have
stayed in the table, and what would sending the corrected six again have answered?

```python
# TODO: (a) a count, eight sends, the count again; (b) eight sends and a count
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
send(ana, "SELECT COUNT(*) FROM enrollments JOIN sections "
          "ON enrollments.section_id = sections.section_id WHERE term = '2027-01'")
send(ana, "BEGIN")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1290, 161, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1291, 162, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1292, 163, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1293, 999, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1294, 165, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1295, 166, '2026-12-02')")
send(ana, "COMMIT")
send(ana, "SELECT COUNT(*) FROM enrollments JOIN sections "
          "ON enrollments.section_id = sections.section_id WHERE term = '2027-01'")
~~~

~~~text
1
BEGIN
INSERT 0 1
INSERT 0 1
INSERT 0 1
insert or update on table "enrollments" violates foreign key constraint
"enrollments_section_id_fkey"
current transaction is aborted, commands ignored until end of transaction block
current transaction is aborted, commands ignored until end of transaction block
ROLLBACK
1
~~~

The fourth is refused by `enrollments_section_id_fkey`: there is no section 999. The fifth and sixth are refused
because the transaction is aborted, and the `COMMIT` answers `ROLLBACK`. The count is 1 before and 1 after, Lucia's
enrollment in 174: none of the six stayed, not even the first three, which were accepted.

**(b)**

~~~python
send(ana, "BEGIN")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1290, 161, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1291, 162, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1292, 163, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1293, 164, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1294, 165, '2026-12-02')")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1295, 166, '2026-12-02')")
send(ana, "COMMIT")
send(ana, "SELECT COUNT(*) FROM enrollments JOIN sections "
          "ON enrollments.section_id = sections.section_id WHERE term = '2027-01'")
~~~

~~~text
BEGIN
INSERT 0 1
INSERT 0 1
INSERT 0 1
INSERT 0 1
INSERT 0 1
INSERT 0 1
COMMIT
7
~~~

**(c)** With no `BEGIN`, each `INSERT` is committed when it ends: the answers would have been `INSERT 0 1` three
times, a refusal, and `INSERT 0 1` twice, and 5 of the 6 rows would have stayed. Sent again, the corrected six
would get a refusal for each of those five, by the primary key of `enrollments`, and only the fourth, the corrected
one, would be added. To load the rest, someone would have to find which rows had stayed. Sent in a transaction, a
load that is refused leaves nothing behind, and is simply run again once corrected, as in Lesson 1.
</details>
<!-- #endregion -->

### Exercise 3: Two clerks raise one capacity

Section 181 gets two more seats, and both clerks, `ana` and `luis`, set out to give them.

**(a)** `ana` and `luis` each send `BEGIN` and read the section's capacity. Each then writes the number read plus 2,
as a number (`SET capacity = 20` if the number read was 18), and commits: `ana` updates and commits, then `luis`
updates and commits. `luis`'s `UPDATE` must come after `ana`'s `COMMIT`: before it, it would wait for her row, and
the notebook would stop there for good, as in Step 5 (d). Predict, then run, and read the capacity before and after.

**(b)** Again, but each writes `SET capacity = capacity + 2`, and `ana`'s `COMMIT` comes before `luis`'s `UPDATE`.

**(c)** `ana` sends `BEGIN` and this `UPDATE`, and does not commit:

~~~
UPDATE sections SET capacity = capacity + 2 WHERE section_id = 181
~~~

Then try the same `UPDATE` with `show_error`, after `SET lock_timeout = '1s'; `, which makes a statement give up
after waiting one second; then `ana` sends `ROLLBACK`. What does the message say about (b), had `luis` sent his
`UPDATE` before `ana`'s `COMMIT`?

```python
# TODO: (a) eight sends, a read before and after; (b) six sends, a read; (c) three sends, a show_error
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
send(ana, "SELECT capacity FROM sections WHERE section_id = 181")
send(ana, "BEGIN")
send(luis, "BEGIN")
send(ana, "SELECT capacity FROM sections WHERE section_id = 181")
send(luis, "SELECT capacity FROM sections WHERE section_id = 181")
send(ana, "UPDATE sections SET capacity = 20 WHERE section_id = 181")
send(ana, "COMMIT")
send(luis, "UPDATE sections SET capacity = 20 WHERE section_id = 181")
send(luis, "COMMIT")
send(ana, "SELECT capacity FROM sections WHERE section_id = 181")
~~~

~~~text
18
BEGIN
BEGIN
18
18
UPDATE 1
COMMIT
UPDATE 1
COMMIT
20
~~~

From 18 to 20: two raises of two seats each, and one of them is lost. `luis` wrote the number he had read before
`ana`'s `COMMIT`, and his `UPDATE` replaced her 20 with the same 20.

**(b)**

~~~python
send(ana, "BEGIN")
send(luis, "BEGIN")
send(ana, "UPDATE sections SET capacity = capacity + 2 WHERE section_id = 181")
send(ana, "COMMIT")
send(luis, "UPDATE sections SET capacity = capacity + 2 WHERE section_id = 181")
send(luis, "COMMIT")
send(ana, "SELECT capacity FROM sections WHERE section_id = 181")
~~~

~~~text
BEGIN
BEGIN
UPDATE 1
COMMIT
UPDATE 1
COMMIT
24
~~~

From 20 to 24: both raises count. Each `UPDATE` reads the capacity when it runs, and `luis`'s ran after `ana`'s
`COMMIT`, so it read her 22.

**(c)**

~~~python
send(ana, "BEGIN")
send(ana, "UPDATE sections SET capacity = capacity + 2 WHERE section_id = 181")
show_error("SET lock_timeout = '1s'; "
           "UPDATE sections SET capacity = capacity + 2 WHERE section_id = 181")
send(ana, "ROLLBACK")
~~~

~~~text
BEGIN
UPDATE 1
canceling statement due to lock timeout
ROLLBACK
~~~

The `UPDATE` of another session waited for the row `ana` had changed and not committed, and gave up after a second.
So had `luis` sent his `UPDATE` in (b) before `ana`'s `COMMIT`, it would have waited for that `COMMIT`, and then
added 2 to her value: the capacity would again end at 24. Capacity 24 stays, since `ana` rolled back.
</details>
<!-- #endregion -->

## Summary

- `INSERT` adds rows, given by value or returned by a query; in these tables, which have no `DEFAULT`, a column it
  does not name gets `NULL`, or is refused when it is `NOT NULL`. `UPDATE ... SET ... WHERE` and
  `DELETE FROM ... WHERE` change and delete the rows the `WHERE` picks: a `SELECT` with the same `WHERE` shows them
  first.
- PostgreSQL answers each change with a command tag that counts the rows of its own table that it added, changed or
  deleted (`INSERT 0 2`, `UPDATE 26`, `DELETE 1`), and refuses a statement whole.
- With no `BEGIN`, each statement a session sends is a transaction of its own, committed when it ends. Between `BEGIN`
  and `COMMIT` its changes are one transaction: the session reads them, the other sessions do not until the `COMMIT`,
  and `ROLLBACK` undoes them all.
- Once a statement is refused inside a transaction, PostgreSQL refuses each statement after it until the transaction
  ends, and a `COMMIT` answers `ROLLBACK`: a move is all or none. With no `BEGIN`, a refusal leaves half of it.
- In read committed, each statement reads what was committed when it began, and its own transaction's changes. Two
  enrollments that count first can both take the last seat. When each program locks the section's row first
  (`SELECT ... FOR UPDATE`), the second lock waits for the end of the first transaction, and the second program counts
  only then.

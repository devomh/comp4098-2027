---
title: "Lab: The Relational Model: Keys and References Between Tables"
unit: "I"
lesson: 2
type: lab
tags: [relational model, "NULL", superkey, candidate key, primary key, foreign key, referential integrity, SQL, university, duckdb]
difficulty: introductory
duration: "80 mins"
---

# Lab: The Relational Model: Keys and References Between Tables

**Goal:** find what identifies a row in the seven files of a university, with queries that count; then declare those rules
in a database, and try to break them to read what it answers. This lab goes with the concept page
[The Relational Model: Keys and References Between Tables](l02_concept_relational_model.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Steps 1 and 2 look for the keys of files that declare none, Step 3 declares them, and Step 4 tries to break them. The lab starts in class, with the Setup and Steps 1 and 2; Steps 3 and 4 and the three exercises of *Your Turn* are for later.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u01_relational/l02_lab_relational_model.ipynb)

## Setup

The first cell installs `jupysql`, which lets a cell hold SQL. Run it once in each session.

```python
%pip install -q jupysql==0.11.1
```

The second cell brings the tools and opens a DuckDB database, `con`. It prints nothing.

```python
%%capture
import textwrap
from pathlib import Path

import duckdb
import requests

con = duckdb.connect()          # a database in memory: it ends with the session
%load_ext sql
%config SqlMagic.feedback = 0
%config SqlMagic.displaycon = False
%sql con --alias uni
```

As in the lab of Lesson 1, a cell that starts with `%%sql` holds SQL only, and runs on the database `con`. `%%sql` must be
the first line of its cell. When a cell has several statements, it shows the result of the last one.

The third cell reads seven files, and makes each one a table with the file's name.

```python
FOLDER = Path("data/university")
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/university"
TABLES = ["departments", "professors", "courses", "students",
          "sections", "enrollments", "student_phones"]

for name in TABLES:
    path = FOLDER / f"{name}.csv"
    if not path.exists():                # on Colab: from the course's site
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path = Path("/tmp") / f"{name}.csv"
        path.write_bytes(reply.content)
    con.read_csv(str(path)).create(name)
    print(f"{name:15}", con.sql(f"SELECT COUNT(*) FROM {name}").fetchone()[0], "rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
departments     6 rows
professors      24 rows
courses         24 rows
students        300 rows
sections        90 rows
enrollments     1388 rows
student_phones  149 rows
~~~
</details>

What one row is, in each table, and its columns:

| Table | One row is | Columns |
|---|---|---|
| `departments` | a department | `dept_id`, `name`, `building` |
| `professors` | a professor | `emp_id`, `name`, `dept_id` |
| `courses` | a course | `course_code`, `title`, `credits`, `prereq_code` |
| `students` | a student | `student_id`, `name`, `email`, `dob` (date of birth) |
| `sections` | a section: a course offered in a term | `section_id`, `course_code`, `term`, `emp_id`, `capacity` |
| `enrollments` | an enrollment: a student in a section | `student_id`, `section_id`, `enrolled_on`, `grade` |
| `student_phones` | a telephone of a student | `student_id`, `phone_number`, `phone_type` |

`term` is the month in which the term begins: `2025-08`, `2026-01` or `2026-08`. `prereq_code` is the code of the course
that comes before. The data is invented for this course: no person in it is real.

The files are what a student receives in practice: rows, with no rule written anywhere. Nothing in them says which column
identifies a student. Finding it is the work of Steps 1 and 2.
<!-- #endregion -->

## Step 1: One column

How many students are called Ana Rivera?

```python
%%sql
SELECT student_id, name, email, dob
FROM students
WHERE name = 'Ana Rivera'
ORDER BY student_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+------------+----------------------------+------------+
| student_id |    name    |           email            |    dob     |
+------------+------------+----------------------------+------------+
|    1025    | Ana Rivera | ana.rivera@campus.example  | 2003-11-16 |
|    1215    | Ana Rivera | ana.rivera2@campus.example | 2003-08-10 |
|    1296    | Ana Rivera |            None            | 2006-07-18 |
+------------+------------+----------------------------+------------+
~~~
</details>

Three students, with three numbers and three dates of birth. The last one has `None` in `email`: that is how the tables of
this lab show `NULL`, a missing value. The SQL boxes of the exercise page show it as `NULL`.
<!-- #endregion -->

Now one section, number 74. Are any of the three in it?

```python
%%sql
SELECT student_id, section_id, grade
FROM enrollments
WHERE section_id = 74
  AND (student_id = 1025 OR student_id = 1215 OR student_id = 1296)
ORDER BY student_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+------------+-------+
| student_id | section_id | grade |
+------------+------------+-------+
|    1025    |     74     |  None |
|    1215    |     74     |  None |
+------------+------------+-------+
~~~
</details>

Two of them are. A grade list of this section with names only would have two lines for Ana Rivera, and nothing to say which
grade belongs to which student. Neither has a grade yet, so `grade` is missing too.
<!-- #endregion -->

The parentheses in that query are needed. `AND` is worked out before `OR`, so without them the condition on the section
would go with the first number only.

So `name` does not identify a student. Which columns could? A column **passes the test** when, on the rows there are, no
value is missing and none is repeated. One row of counts tells it: `COUNT(*)` counts the rows, and
`COUNT(DISTINCT x)` counts the different values of `x` and skips `NULL`. The column passes when the two are equal.

```python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT student_id) AS ids,
       COUNT(DISTINCT name) AS names, COUNT(DISTINCT email) AS emails
FROM students
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-----+-----+-------+--------+
|  n  | ids | names | emails |
+-----+-----+-------+--------+
| 300 | 300 |  293  |  291   |
+-----+-----+-------+--------+
~~~
</details>
<!-- #endregion -->

Only `student_id` has as many different values as there are rows. The other two have fewer, and the count does not say why:
some value repeats, or some value is missing, or both. Ask `name` first: one group for each name, the largest group first.

```python
%%sql
SELECT name, COUNT(*) AS n
FROM students
GROUP BY name
ORDER BY n DESC, name
LIMIT 1
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+---+
|    name    | n |
+------------+---+
| Ana Rivera | 3 |
+------------+---+
~~~
</details>
<!-- #endregion -->

A value that repeats is enough to rule the column out. The same question for `email`, with three groups on screen:

```python
%%sql
SELECT email, COUNT(*) AS n
FROM students
GROUP BY email
ORDER BY n DESC, email
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---------------------------------+---+
|              email              | n |
+---------------------------------+---+
|               None              | 9 |
|  adriana.aponte@campus.example  | 1 |
| adriana.figueroa@campus.example | 1 |
+---------------------------------+---+
~~~
</details>

`GROUP BY` puts the 9 rows without an e-mail in one group. The next group has one row, and the groups go from the largest to
the smallest, so no e-mail repeats. `email` fails for another reason than `name`: its values are all different today, but
some are missing, and a missing value identifies nobody.
<!-- #endregion -->

### Your part: courses and dates of birth

**(a)** For `courses`, in one row: the rows, and how many different `course_code`, `title` and `prereq_code` there are.

```python
# %%sql
# SELECT COUNT(*) AS n, COUNT(DISTINCT course_code) AS codes,
#        COUNT(____) AS titles, COUNT(____) AS prereqs
# FROM courses
```

**(b)** How many courses have no `prereq_code`?

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM courses
# WHERE ____
```

**(c)** Which of the three columns pass the test? For `prereq_code`, do the missing values alone explain its count? Ask
for the prerequisite that appears in most rows, with the missing ones left out. Break ties by the code.

```python
# %%sql
# SELECT prereq_code, COUNT(*) AS n
# FROM courses
# WHERE ____
# GROUP BY ____
# ORDER BY ____
# LIMIT 1
```

**(d)** For `students`, how many different `dob` are there, and how many are missing? Were two students born on the same
day?

```python
# %%sql
# SELECT ____ AS dates
# FROM students
```

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM students
# WHERE ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT course_code) AS codes,
       COUNT(DISTINCT title) AS titles, COUNT(DISTINCT prereq_code) AS prereqs
FROM courses
~~~

~~~text
+----+-------+--------+---------+
| n  | codes | titles | prereqs |
+----+-------+--------+---------+
| 24 |   24  |   24   |    12   |
+----+-------+--------+---------+
~~~

**(b)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM courses
WHERE prereq_code IS NULL
~~~

~~~text
+---+
| n |
+---+
| 6 |
+---+
~~~

`WHERE prereq_code = NULL` would give 0: nothing is equal to `NULL`, so no row passes that condition.

**(c)** `course_code` and `title` pass. `prereq_code` does not, and the missing values are only part of the reason: 18
courses have a prerequisite, and there are 12 different ones, so some repeat.

~~~python
%%sql
SELECT prereq_code, COUNT(*) AS n
FROM courses
WHERE prereq_code IS NOT NULL
GROUP BY prereq_code
ORDER BY n DESC, prereq_code
LIMIT 1
~~~

~~~text
+-------------+---+
| prereq_code | n |
+-------------+---+
|   BIOL2101  | 2 |
+-------------+---+
~~~

Two courses ask for BIOL2101.

**(d)**

~~~python
%%sql
SELECT COUNT(DISTINCT dob) AS dates
FROM students
~~~

~~~text
+-------+
| dates |
+-------+
|  280  |
+-------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM students
WHERE dob IS NULL
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

Yes. There are 300 students and 280 dates, and no date is missing, so some students share theirs.
</details>
<!-- #endregion -->

## Step 2: Several columns together

One row of `enrollments` is a student in a section. Start with each column alone.

```python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT student_id) AS students,
       COUNT(DISTINCT section_id) AS sections
FROM enrollments
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------+----------+----------+
|  n   | students | sections |
+------+----------+----------+
| 1388 |   292    |    90    |
+------+----------+----------+
~~~
</details>
<!-- #endregion -->

Neither passes, and the meaning of the table says why: a student takes several sections, and a section has several students.
What about the two together, the pair `{student_id, section_id}`? `GROUP BY student_id, section_id` makes one group for each
different pair. Put the largest group first and look at that one only.

```python
%%sql
SELECT student_id, section_id, COUNT(*) AS n
FROM enrollments
GROUP BY student_id, section_id
ORDER BY n DESC, student_id, section_id
LIMIT 1
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+------------+---+
| student_id | section_id | n |
+------------+------------+---+
|    1001    |     2      | 1 |
+------------+------------+---+
~~~
</details>
<!-- #endregion -->

The number that matters is `n`. The largest group has one row, so they all have one: no pair repeats. The test has a second
half: is either of the two missing in some row?

```python
%%sql
SELECT COUNT(*) AS n
FROM enrollments
WHERE student_id IS NULL OR section_id IS NULL
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~
</details>

None is missing, so the pair passes. It has no column to spare either: take one out, and the column that is left
does not pass, as the first query of this step showed.

The test speaks of the rows of today. That the pair is a **key** comes from a rule of the university: a student is in a
section once. Section 2 of the [concept page](l02_concept_relational_model.qmd) explains the difference.
<!-- #endregion -->

### Your part: what else identifies a row?

**(a)** In `sections`, could `{course_code, term, emp_id}` be the key? Write both queries: the largest group, with ties in
the order of the columns, and the count of rows where any of the three is missing.

```python
# %%sql
# SELECT course_code, term, emp_id, COUNT(*) AS n
# FROM sections
# GROUP BY ____
# ORDER BY ____
# LIMIT 1
```

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM sections
# WHERE ____
```

**(b)** In `enrollments`, does `{student_id, enrolled_on}` pass?

```python
# %%sql
# SELECT ____, COUNT(*) AS n
# FROM enrollments
# GROUP BY ____
# ORDER BY ____
# LIMIT 1
```

**(c)** By rule, a student is in a section once. Is `{student_id, section_id, grade}` a superkey of `enrollments`? Is it a
candidate key? Count the rows with no grade. Does the test decide the first question?

```python
# %%sql
# SELECT ____
# FROM enrollments
# WHERE ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** No.

~~~python
%%sql
SELECT course_code, term, emp_id, COUNT(*) AS n
FROM sections
GROUP BY course_code, term, emp_id
ORDER BY n DESC, course_code, term, emp_id
LIMIT 1
~~~

~~~text
+-------------+---------+--------+---+
| course_code |   term  | emp_id | n |
+-------------+---------+--------+---+
|   BIOL1101  | 2025-08 |  109   | 2 |
+-------------+---------+--------+---+
~~~

Professor 109 taught two sections of BIOL1101 in the term of `2025-08`. That repeat is enough to rule the set out. It fails
the other half too:

~~~python
%%sql
SELECT COUNT(*) AS n
FROM sections
WHERE course_code IS NULL OR term IS NULL OR emp_id IS NULL
~~~

~~~text
+---+
| n |
+---+
| 4 |
+---+
~~~

What is missing in those 4 rows is `emp_id`: they have no professor yet.

That is why the university numbers its sections: `section_id` has 90 different values in 90 rows, so it passes the test.

**(b)** No.

~~~python
%%sql
SELECT student_id, enrolled_on, COUNT(*) AS n
FROM enrollments
GROUP BY student_id, enrolled_on
ORDER BY n DESC, student_id, enrolled_on
LIMIT 1
~~~

~~~text
+------------+-------------+---+
| student_id | enrolled_on | n |
+------------+-------------+---+
|    1053    |  2025-07-25 | 2 |
+------------+-------------+---+
~~~

A student can enroll in two sections on the same day, as 1053 did.

**(c)** It is a superkey, because it contains the pair `{student_id, section_id}`, which by rule identifies the row. It is
not a candidate key: `grade` is to spare.

~~~python
%%sql
SELECT COUNT(*) AS n
FROM enrollments
WHERE grade IS NULL
~~~

~~~text
+-----+
|  n  |
+-----+
| 431 |
+-----+
~~~

The test does not decide it. The set fails the test by those `NULL` alone, the 431 grades not given yet, and a `NULL` in
`grade` takes nothing from the pair. For a set of several columns, a repeat says "not a superkey"; a `NULL` says only "not a
candidate key".
</details>
<!-- #endregion -->

## Step 3: Declare the rules

So far the rules are in your head. In this step the database learns them: you make the tables again, with their keys
declared, and bring the rows in. You only read the `CREATE TABLE` statements here; you will write them from Lesson 4 on.

**Run the cells of this step once.** A second run stops with an error. To repeat them, restart the session and run the lab
from the top.

First, the tables that came from the files give up their names: `students` becomes `students_file`, and so on for five
tables. This cell prints nothing.

```python
KEYED = ["students", "professors", "courses", "sections", "enrollments"]
for name in KEYED:
    con.execute(f"ALTER TABLE {name} RENAME TO {name}_file")
```

Now three tables whose definitions declare no foreign key:

```python
%%sql
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name       VARCHAR,
    email      VARCHAR,
    dob        DATE
);
CREATE TABLE professors (
    emp_id  INTEGER PRIMARY KEY,
    name    VARCHAR,
    dept_id INTEGER
);
CREATE TABLE courses (
    course_code VARCHAR PRIMARY KEY,
    title       VARCHAR,
    credits     INTEGER,
    prereq_code VARCHAR
);
DESCRIBE students
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------------+-------------+------+------+---------+-------+
| column_name | column_type | null | key  | default | extra |
+-------------+-------------+------+------+---------+-------+
|  student_id |   INTEGER   |  NO  | PRI  |   None  |  None |
|     name    |   VARCHAR   | YES  | None |   None  |  None |
|    email    |   VARCHAR   | YES  | None |   None  |  None |
|     dob     |     DATE    | YES  | None |   None  |  None |
+-------------+-------------+------+------+---------+-------+
~~~
</details>

Read one definition line by line. `CREATE TABLE students (` gives the name. Each line inside has a column and its
type: `INTEGER`, `VARCHAR` (text) or `DATE`. `PRIMARY KEY` after `student_id` declares that this column identifies the
rows. The table starts with no rows.
<!-- #endregion -->

`DESCRIBE students` shows what the database understood. Each of its rows is a column of `students`. `null` says whether a
value can be missing, and `PRI` in `key` marks the primary key. You wrote nothing about `NULL`: `student_id` has `NO`
there because it is the primary key. We do not use `default` and `extra`.

Each primary key of this cell passes the test: `student_id` and `course_code` passed it in Step 1, and `emp_id`, the number
of a professor, has 24 different values in the 24 rows of `professors`.

The other two tables declare theirs: `sections` points to `courses` and `professors`, and `enrollments` to `students`
and `sections`.

```python
%%sql
CREATE TABLE sections (
    section_id  INTEGER PRIMARY KEY,
    course_code VARCHAR,
    term        VARCHAR,
    emp_id      INTEGER,
    capacity    INTEGER,
    FOREIGN KEY (course_code) REFERENCES courses (course_code),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
CREATE TABLE enrollments (
    student_id  INTEGER,
    section_id  INTEGER,
    enrolled_on DATE,
    grade       VARCHAR,
    PRIMARY KEY (student_id, section_id),
    FOREIGN KEY (student_id) REFERENCES students (student_id),
    FOREIGN KEY (section_id) REFERENCES sections (section_id)
);
DESCRIBE enrollments
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------------+-------------+------+------+---------+-------+
| column_name | column_type | null | key  | default | extra |
+-------------+-------------+------+------+---------+-------+
|  student_id |   INTEGER   |  NO  | PRI  |   None  |  None |
|  section_id |   INTEGER   |  NO  | PRI  |   None  |  None |
| enrolled_on |     DATE    | YES  | None |   None  |  None |
|    grade    |   VARCHAR   | YES  | None |   None  |  None |
+-------------+-------------+------+------+---------+-------+
~~~
</details>

Three lines to read slowly:

- `FOREIGN KEY (course_code) REFERENCES courses (course_code)`: the course of a section, when it is not missing, must
  be one of the courses in `courses`.
- `PRIMARY KEY (student_id, section_id)`: a primary key of two columns goes in a line of its own. It is the pair of
  Step 2.
- `FOREIGN KEY (student_id) REFERENCES students (student_id)`: the student of an enrollment must be in `students`. The next
  line says the same about its section.

`DESCRIBE` marks the two columns of the primary key. It does not show the foreign keys.
<!-- #endregion -->

Now the rows. Each `INSERT` copies a whole file's table into the new one, and the database checks every row against the
rules.

```python
for name in KEYED:                       # the order matters
    con.execute(f"INSERT INTO {name} SELECT * FROM {name}_file")
    print(f"{name:12}", con.sql(f"SELECT COUNT(*) FROM {name}").fetchone()[0], "rows accepted")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
students     300 rows accepted
professors   24 rows accepted
courses      24 rows accepted
sections     90 rows accepted
enrollments  1388 rows accepted
~~~
</details>

Every row entered, as many as each file had, so the files break none of these rules. Now it is the database that says it, and
it will say it about each row that comes later.

One column that points to another table has no rule yet: `dept_id`, in `professors`. A foreign key needs a declared key to
point to, and `departments` declares none. You look for it in Exercise 1.
<!-- #endregion -->

### Your part: read the rules

**(a)** Which columns of `sections` can be missing?

```python
# %%sql
# ____ sections
```

**(b)** `DESCRIBE enrollments` shows `PRI` twice. Does the table have two primary keys?

**(c)** Why does the last cell fill `students` before `enrollments`?

**(d)** One column of `courses` points to a course, and no rule declares it. Which one?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
DESCRIBE sections
~~~

~~~text
+-------------+-------------+------+------+---------+-------+
| column_name | column_type | null | key  | default | extra |
+-------------+-------------+------+------+---------+-------+
|  section_id |   INTEGER   |  NO  | PRI  |   None  |  None |
| course_code |   VARCHAR   | YES  | None |   None  |  None |
|     term    |   VARCHAR   | YES  | None |   None  |  None |
|    emp_id   |   INTEGER   | YES  | None |   None  |  None |
|   capacity  |   INTEGER   | YES  | None |   None  |  None |
+-------------+-------------+------+------+---------+-------+
~~~

All but `section_id`. `emp_id` can be missing even though it is a foreign key, and that is why the 4 sections without a
professor entered.

**(b)** No. It has one, made of two columns. A table has at most one primary key.

**(c)** Each enrollment must find its student. With `students` still without rows, the first enrollment would hold a
number that is in no row of `students`, and the database would refuse it.

**(d)** `prereq_code`: when it is not missing, its value is the `course_code` of another row of the same table. Its rule
waits for Lesson 7.
</details>
<!-- #endregion -->

## Step 4: Try to break them

A rule shows its worth when somebody breaks it. A failed cell would stop the notebook, so we try each change through a small
function.

```python
def show_error(sql):
    """Try a statement, print what the database says, and undo it."""
    con.begin()
    try:
        con.execute(sql)
        print("accepted")
    except duckdb.Error as error:
        print(textwrap.fill(str(error), 84))
    finally:
        con.rollback()
```

This cell prints nothing: it only defines the function. `con.begin()` opens a transaction, and `con.execute(sql)` tries
the statement. If the database refuses it, the `except` part takes the error and prints its message, in lines of at most 84
characters. `finally` runs in both cases, and `con.rollback()` undoes the change. So every trial starts from the same tables,
and `accepted` means that the database would let the change in.

A student with a number already in use, first in the table of the file and then in the one with rules. `INSERT INTO t VALUES
(...)` adds one row, with its values in the order of the columns.

```python
show_error("INSERT INTO students_file VALUES (1025, 'Someone Else', NULL, NULL)")
show_error("INSERT INTO students VALUES (1025, 'Someone Else', NULL, NULL)")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
accepted
Constraint Error: Duplicate key "student_id: 1025" violates primary key constraint.
~~~
</details>

The same row, two answers. `students_file` has no rule, so it would have kept two different people with the number 1025.
`students` refuses the second one, and the message names the rule and the value that repeats.
<!-- #endregion -->

Next, an enrollment in section 999:

```python
show_error("INSERT INTO enrollments VALUES (1025, 999, DATE '2026-08-01', NULL)")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Constraint Error: Violates foreign key constraint because key "section_id: 999" does
not exist in the referenced table
~~~
</details>

There is no section 999, so the value is not in the key it points to. The message gives the column and the value:
`section_id: 999`.
<!-- #endregion -->

A foreign key also watches the other side. `DELETE FROM t WHERE ...` takes rows out; here, the student 1025:

```python
show_error("DELETE FROM students WHERE student_id = 1025")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Constraint Error: Violates foreign key constraint because key "student_id: 1025" is
still referenced by a foreign key in a different table. If this is an unexpected
constraint violation, please refer to our foreign key limitations in the
documentation
~~~
</details>

The student still has enrollments, and without her row they would hold a number that is in no row of `students`. The last
sentence of the message is for
refusals that nobody expects, caused by the limits of DuckDB itself. This one is expected: it is the foreign key at work.
<!-- #endregion -->

### Your part: predict, then try

Six changes are waiting. Before you try them, look up what you need, one query each.

Is student 1025 or student 1215 already in section 75?

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM enrollments
# WHERE section_id = ____ AND (____)
```

Do sections 75 and 91 exist?

```python
# %%sql
# SELECT section_id
# FROM sections
# WHERE ____
```

Does professor 112 have any section?

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM ____
# WHERE ____
```

Which of the codes COMP2101 and COMP9999 are in `courses`?

```python
# %%sql
# SELECT course_code, COUNT(*) AS n
# FROM courses
# WHERE ____
# GROUP BY course_code
# ORDER BY course_code
```

Now predict each of the six: `accepted`, or the key that refuses it, primary or foreign. Write your predictions first, and
then take out the `#` of one `show_error` at a time.

```python
# (a) my prediction: ____
# show_error("INSERT INTO enrollments VALUES (1025, 75, DATE '2026-08-01', NULL)")
# (b) my prediction: ____
# show_error("INSERT INTO enrollments VALUES (1025, 74, DATE '2026-08-01', NULL)")
# (c) my prediction: ____
# show_error("INSERT INTO sections VALUES (91, 'COMP2101', '2026-08', NULL, 20)")
# (d) my prediction: ____
# show_error("INSERT INTO sections VALUES (91, 'COMP9999', '2026-08', 101, 20)")
# (e) my prediction: ____
# show_error("DELETE FROM professors WHERE emp_id = 112")
# (f) my prediction: ____
# show_error("INSERT INTO enrollments VALUES (1215, 75, DATE '2026-08-01', NULL)")
```

**(g)** The enrollment of (f) was for student 1025, the other Ana Rivera: somebody typed the wrong number. What would have
caught the mistake?

<!-- #region -->
<details><summary>Solution and expected output</summary>

The queries. Neither student is in section 75:

~~~python
%%sql
SELECT COUNT(*) AS n
FROM enrollments
WHERE section_id = 75 AND (student_id = 1025 OR student_id = 1215)
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

One row: section 75 exists, and section 91 does not:

~~~python
%%sql
SELECT section_id
FROM sections
WHERE section_id = 75 OR section_id = 91
~~~

~~~text
+------------+
| section_id |
+------------+
|     75     |
+------------+
~~~

Professor 112 has no section:

~~~python
%%sql
SELECT COUNT(*) AS n
FROM sections
WHERE emp_id = 112
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

COMP2101 is a course, and COMP9999 is not:

~~~python
%%sql
SELECT course_code, COUNT(*) AS n
FROM courses
WHERE course_code = 'COMP2101' OR course_code = 'COMP9999'
GROUP BY course_code
ORDER BY course_code
~~~

~~~text
+-------------+---+
| course_code | n |
+-------------+---+
|   COMP2101  | 1 |
+-------------+---+
~~~

The six changes, in order:

~~~python
show_error("INSERT INTO enrollments VALUES (1025, 75, DATE '2026-08-01', NULL)")
show_error("INSERT INTO enrollments VALUES (1025, 74, DATE '2026-08-01', NULL)")
show_error("INSERT INTO sections VALUES (91, 'COMP2101', '2026-08', NULL, 20)")
show_error("INSERT INTO sections VALUES (91, 'COMP9999', '2026-08', 101, 20)")
show_error("DELETE FROM professors WHERE emp_id = 112")
show_error("INSERT INTO enrollments VALUES (1215, 75, DATE '2026-08-01', NULL)")
~~~

~~~text
accepted
Constraint Error: Duplicate key "student_id: 1025, section_id: 74" violates primary
key constraint.
accepted
Constraint Error: Violates foreign key constraint because key "course_code:
COMP9999" does not exist in the referenced table
accepted
accepted
~~~

- **(a)** Accepted. Student 1025 is in `enrollments` already, but the pair (1025, 75) is not, and the key is the pair.
- **(b)** Refused by the primary key. You saw that pair in Step 1: this Ana Rivera is in section 74.
- **(c)** Accepted. The number 91 is free and the course exists. `NULL` in `emp_id` points to nobody, so there is nothing to
  look for in `professors`.
- **(d)** Refused by the foreign key of `course_code`: no course has the code COMP9999.
- **(e)** Accepted. No section points to this professor.
- **(f)** Accepted. Both students exist, and the pair (1215, 75) is new.
- **(g)** No key. The row points to a real student, and the database cannot know that she is the wrong one. A person can
  catch it, by looking at the number and the date of birth, and not only at the name.
</details>
<!-- #endregion -->

## Your Turn

Three exercises. You write the queries, and their forms are the ones of Steps 1 and 2.

### Exercise 1: Two tables not used yet

**(a)** For `departments`, in one row: the rows, and how many different values each of its three columns has. Which columns
pass the test?

```python
# TODO: your query on departments
```

**(b)** The same for `student_phones`.

```python
# TODO: your query on student_phones
```

**(c)** `student_phones` has three pairs of columns. For each pair, show the first row of its groups: the largest group
first, with ties in the order of the two columns.

```python
# TODO: the pair student_id, phone_number
```

```python
# TODO: the pair student_id, phone_type
```

```python
# TODO: the pair phone_number, phone_type
```

**(d)** Show with one query that nothing is missing in `student_phones`. If these rows stood for all that may come, which
would be the candidate keys? What do the repeats mean, for a student and for a telephone?

**Hint for (d):** one `WHERE`, with two `OR`.

```python
# TODO: your query for (d)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT dept_id) AS ids,
       COUNT(DISTINCT name) AS names, COUNT(DISTINCT building) AS buildings
FROM departments
~~~

~~~text
+---+-----+-------+-----------+
| n | ids | names | buildings |
+---+-----+-------+-----------+
| 6 |  6  |   6   |     3     |
+---+-----+-------+-----------+
~~~

`dept_id` and `name` pass. `building` does not: the 6 departments are in 3 buildings.

**(b)**

~~~python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT student_id) AS students,
       COUNT(DISTINCT phone_number) AS numbers, COUNT(DISTINCT phone_type) AS types
FROM student_phones
~~~

~~~text
+-----+----------+---------+-------+
|  n  | students | numbers | types |
+-----+----------+---------+-------+
| 149 |   122    |   147   |   2   |
+-----+----------+---------+-------+
~~~

No column passes: each count is below 149.

**(c)**

~~~python
%%sql
SELECT student_id, phone_number, COUNT(*) AS n
FROM student_phones
GROUP BY student_id, phone_number
ORDER BY n DESC, student_id, phone_number
LIMIT 1
~~~

~~~text
+------------+--------------+---+
| student_id | phone_number | n |
+------------+--------------+---+
|    1001    | 939-555-0157 | 1 |
+------------+--------------+---+
~~~

~~~python
%%sql
SELECT student_id, phone_type, COUNT(*) AS n
FROM student_phones
GROUP BY student_id, phone_type
ORDER BY n DESC, student_id, phone_type
LIMIT 1
~~~

~~~text
+------------+------------+---+
| student_id | phone_type | n |
+------------+------------+---+
|    1133    |   mobile   | 2 |
+------------+------------+---+
~~~

~~~python
%%sql
SELECT phone_number, phone_type, COUNT(*) AS n
FROM student_phones
GROUP BY phone_number, phone_type
ORDER BY n DESC, phone_number, phone_type
LIMIT 1
~~~

~~~text
+--------------+------------+---+
| phone_number | phone_type | n |
+--------------+------------+---+
| 787-555-0135 |    home    | 2 |
+--------------+------------+---+
~~~

The first pair has no repeat. The other two do.

**(d)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM student_phones
WHERE student_id IS NULL OR phone_number IS NULL OR phone_type IS NULL
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

Only `{student_id, phone_number}`. It does not repeat, and neither of its columns passes alone, so none is to spare. Every
other set repeats, except the three columns together, where `phone_type` is to spare.

The repeats say what the university allows. A student can have two mobiles, as 1133 has. Two students can share the telephone
of one home: 787-555-0135 is in two rows, and they are not of the same student, because the first pair has no repeat.
</details>
<!-- #endregion -->

### Exercise 2: The new professor

Work on `professors_file` and `students_file`, the tables of the files, with no rules.

**(a)** For `professors_file`, in one row: the rows and the different names. Does `name` pass the test?

```python
# TODO: your query for (a)
```

**(b)** A new professor arrives. Run this cell **once**: each run adds one more row. It shows how many rows it added.

```python
%%sql
INSERT INTO professors_file VALUES (125, 'Emilio Marrero', 20)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------+
| Count |
+-------+
|   1   |
+-------+
~~~
</details>
<!-- #endregion -->

Repeat your query of (a). Then find the name that explains the change.

```python
# TODO: your query of (a), again
```

```python
# TODO: which name is it?
```

**(c)** Suppose that `name` had been declared the primary key of the professors. What would have happened with the new one,
and who would be wrong?

**(d)** In `students_file`, does the pair `{name, dob}` pass the test? Write the two queries, with ties in the order of the
two columns. Would you choose it as the primary key?

```python
# TODO: does any pair repeat?
```

```python
# TODO: is anything missing?
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** and **(b)** are the same query. Before the new professor it gives 24 and 24, so `name` passes the test. After:

~~~python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT name) AS names
FROM professors_file
~~~

~~~text
+----+-------+
| n  | names |
+----+-------+
| 25 |   24  |
+----+-------+
~~~

There are 25 professors and 24 names, so `name` does not pass any more.

~~~python
%%sql
SELECT name, COUNT(*) AS n
FROM professors_file
GROUP BY name
ORDER BY n DESC, name
LIMIT 1
~~~

~~~text
+----------------+---+
|      name      | n |
+----------------+---+
| Emilio Marrero | 2 |
+----------------+---+
~~~

**(c)** The database would refuse the row, and the new professor is a real person with a number of his own. The mistake is the
choice of the key, not the person. In (a) `name` passed because nobody had repeated a name yet, and no rule says that nobody will.

**(d)**

~~~python
%%sql
SELECT name, dob, COUNT(*) AS n
FROM students_file
GROUP BY name, dob
ORDER BY n DESC, name, dob
LIMIT 1
~~~

~~~text
+----------------+------------+---+
|      name      |    dob     | n |
+----------------+------------+---+
| Adriana Aponte | 2004-10-19 | 1 |
+----------------+------------+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM students_file
WHERE name IS NULL OR dob IS NULL
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

It passes: no pair repeats and nothing is missing. It is still a bad primary key. Nothing stops two people with the same name
from being born on the same day, and a person's name can change. The university gives each `student_id` so as not to repeat:
that is a rule, and the key should rest on a rule.
</details>
<!-- #endregion -->

### Exercise 3: Ten requests

A web form saved ten requests to enroll. This cell puts them in a table with no rules, `web_requests`.

```python
%%sql
CREATE OR REPLACE TABLE web_requests (student_id INTEGER, section_id INTEGER);
INSERT INTO web_requests VALUES
    (1010, 75), (1025, 74), (1044, 81), (1044, 81), (NULL, 66),
    (1087, 999), (1120, 62), (1120, 75), (1212, NULL), (1400, 70);
SELECT COUNT(*) AS n FROM web_requests
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+----+
| n  |
+----+
| 10 |
+----+
~~~
</details>
<!-- #endregion -->

**(a)** Which pair of student and section repeats?

```python
# TODO: your query for (a)
```

**(b)** Which rows have a missing value?

```python
# TODO: your query for (b)
```

**(c)** This cell sends the ten requests to `enrollments` in one statement. How many enter? What does the message say?

```python
show_error("INSERT INTO enrollments "
           "SELECT student_id, section_id, DATE '2026-08-10', NULL FROM web_requests")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Constraint Error: Duplicate key "student_id: 1025, section_id: 74" violates primary
key constraint.
~~~
</details>
<!-- #endregion -->

**(d)** Suppose that the requests are sent one by one, in their order, and that each one accepted is kept. Which ones would
enter? Reason it out, with queries on `students`, `sections` and `enrollments`. What do your queries of (a) and (b) not
show?

**Hint for (d):** does each request point to a student and a section that exist? One of the queries is on `sections`, with
`WHERE section_id = 999`.

```python
# TODO: your queries for (d), one in each cell
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT student_id, section_id, COUNT(*) AS n
FROM web_requests
GROUP BY student_id, section_id
ORDER BY n DESC, student_id, section_id
LIMIT 1
~~~

~~~text
+------------+------------+---+
| student_id | section_id | n |
+------------+------------+---+
|    1044    |     81     | 2 |
+------------+------------+---+
~~~

**(b)** Two rows:

~~~python
%%sql
SELECT student_id, section_id
FROM web_requests
WHERE student_id IS NULL OR section_id IS NULL
ORDER BY student_id, section_id
~~~

~~~text
+------------+------------+
| student_id | section_id |
+------------+------------+
|    1212    |    None    |
|    None    |     66     |
+------------+------------+
~~~

**(c)** None. One statement is all or nothing: a single row that breaks a rule stops the ten. The message names one
problem, that student 1025 is already in section 74, and says nothing of the others.

**(d)** Look up each student, each section and each pair. The students, without the missing one:

~~~python
%%sql
SELECT student_id
FROM students
WHERE student_id = 1010 OR student_id = 1025 OR student_id = 1044 OR student_id = 1087
   OR student_id = 1120 OR student_id = 1212 OR student_id = 1400
ORDER BY student_id
~~~

~~~text
+------------+
| student_id |
+------------+
|    1010    |
|    1025    |
|    1044    |
|    1087    |
|    1120    |
|    1212    |
+------------+
~~~

Student 1400 does not exist. Section 999 does not either:

~~~python
%%sql
SELECT COUNT(*) AS n
FROM sections
WHERE section_id = 999
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

The same query with 62, 70, 74, 75 and 81 gives 1 each time. Then the pairs that point to a student and a section that exist.
Is any of them in `enrollments` already?

~~~python
%%sql
SELECT student_id, section_id
FROM enrollments
WHERE (student_id = 1010 AND section_id = 75) OR (student_id = 1025 AND section_id = 74)
   OR (student_id = 1044 AND section_id = 81) OR (student_id = 1120 AND section_id = 62)
   OR (student_id = 1120 AND section_id = 75)
ORDER BY student_id, section_id
~~~

~~~text
+------------+------------+
| student_id | section_id |
+------------+------------+
|    1025    |     74     |
+------------+------------+
~~~

So 4 requests would enter and 6 would be refused:

| Request | Answer | Why |
|---|---|---|
| (1010, 75) | accepted | both exist, and the pair is new |
| (1025, 74) | refused | primary key: the pair is in `enrollments` already |
| (1044, 81) | accepted | the first time |
| (1044, 81) | refused | primary key: the first one is in now |
| (`NULL`, 66) | refused | primary key: none of its columns can be missing |
| (1087, 999) | refused | foreign key: there is no section 999 |
| (1120, 62) | accepted | both exist, and the pair is new |
| (1120, 75) | accepted | the same student, another pair |
| (1212, `NULL`) | refused | primary key: none of its columns can be missing |
| (1400, 70) | refused | foreign key: there is no student 1400 |

For the two requests with a missing value, the message would say "NOT NULL constraint failed": a primary key brings that rule
with it.

The queries of (a) and (b) read `web_requests` only. They miss the request of 1025, section 999 and student 1400, because the
proof is in other tables. One query over two tables can find them: that is Lesson 5.

`show_error` is not the tool for (d). It would accept (1044, 81) both times, because it undoes the first one before the
second arrives.
</details>
<!-- #endregion -->

## Summary

- **A missing value** is `NULL`, shown as `None` in this lab. Look for it with `IS NULL`, never with `=`.
- **One column** passes the test when `COUNT(DISTINCT x)` equals `COUNT(*)`. When it is smaller, `GROUP BY` says whether a
  value repeats, and `IS NULL` whether one is missing.
- **Several columns** take two queries: the largest group of `GROUP BY a, b`, and the rows where `a IS NULL OR b IS NULL`.
- **The test rules out; the rule decides.** The name of a professor passed until one more professor arrived.
- **A declared key** is checked by the database in each change. A primary key refuses a repeat and a missing value. A foreign
  key refuses a value that is not in the key it points to, though not a `NULL`, and the deletion of a row that others
  point to.
- **No key sees a row that points to the wrong person.** Student 1215 in place of 1025 was accepted.
- You found these keys in tables that existed already. Lesson 3 starts earlier: it draws the tables and how they point to each other
  before there is any row.

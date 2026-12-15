---
title: "Lab: Normalization: Anomalies, Functional Dependencies and 1NF to 3NF"
unit: "I"
lesson: 5
type: lab
tags: [normalization, anomalies, functional dependency, normal forms, SELECT DISTINCT, JOIN, SQL, university, duckdb]
difficulty: introductory
duration: "80 mins"
---

# Lab: Normalization: Anomalies, Functional Dependencies and 1NF to 3NF

**Goal:** load the registrar's roster, one wide table with a row for each enrollment, and find what its copies do: the
anomalies they bring, the dependencies its rows pass or refute, a split into Lesson 4's tables, and the joins that put it
back. This lab goes with the concept page
[Normalization: Anomalies, Functional Dependencies and 1NF to 3NF](l05_concept_normalization.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 finds the roster's copies and anomalies, Step 2 tests its dependencies, Step 3 splits it into five tables, and the two exercises of *Your Turn* join the parts again. Before a cell that tries rows or tests a dependency, write in a text cell what you expect; then run it. A cell that creates a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top. In class you run Setup, Step 1 and Step 2; Step 3 and *Your Turn* are for afterwards.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u01_relational/l05_lab_normalization.ipynb)

## Setup

The first cell installs `jupysql`, which lets a cell hold SQL. Run it once in each session.

```python
%pip install -q jupysql==0.11.1
```

The second cell brings the tools and opens a DuckDB database, `con`. It prints nothing.

```python
%%capture
from pathlib import Path
import textwrap

import duckdb
import requests

con = duckdb.connect()          # a database in memory: it ends with the session
%load_ext sql
%config SqlMagic.feedback = 0
%config SqlMagic.displaycon = False
%sql con --alias uni
```

The third cell loads the registrar's file as the table `roster_file`. On your computer it reads `data/roster.csv`; on
Colab it downloads the file from the course's site.

```python
path = Path("data/roster.csv")
if not path.exists():                    # on Colab: from the course's site
    reply = requests.get("https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/roster.csv", timeout=60)
    reply.raise_for_status()
    path = Path("/tmp/roster.csv")
    path.write_bytes(reply.content)
con.read_csv(str(path)).create("roster_file")
print("roster_file", con.sql("SELECT COUNT(*) FROM roster_file").fetchone()[0], "rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
roster_file 1388 rows
~~~
</details>
<!-- #endregion -->

The fourth cell makes `roster`, with the file's nine columns and the key `{student_id, section_id}`: a student enrolls in
a section once. It copies the file's rows in and shows three of them.

```python
%%sql
CREATE TABLE roster (
    student_id   INTEGER,
    student_name VARCHAR,
    section_id   INTEGER,
    term         VARCHAR,
    course_code  VARCHAR,
    title        VARCHAR,
    emp_id       INTEGER,
    professor    VARCHAR,
    grade        VARCHAR,
    PRIMARY KEY (student_id, section_id)
);
INSERT INTO roster SELECT * FROM roster_file;
SELECT * FROM roster LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+-----------------+------------+---------+-------------+-----------------+--------+----------------+-------+
| student_id |   student_name  | section_id |   term  | course_code |      title      | emp_id |   professor    | grade |
+------------+-----------------+------------+---------+-------------+-----------------+--------+----------------+-------+
|    1037    |  Pablo Marrero  |     1      | 2025-08 |   BIOL1101  | General Biology |  109   | Rafael Serrano |   D   |
|    1039    |   Irene Flores  |     1      | 2025-08 |   BIOL1101  | General Biology |  109   | Rafael Serrano |   C   |
|    1044    | Carlos Figueroa |     1      | 2025-08 |   BIOL1101  | General Biology |  109   | Rafael Serrano |   F   |
+------------+-----------------+------------+---------+-------------+-----------------+--------+----------------+-------+
~~~
</details>

Each row is one enrollment, and it carries what the university knows about its student, its section, the section's
course and the course's professor. The three rows are three students of section 1, and each of them says again that
section 1 is BIOL1101 of 2025-08, that BIOL1101 is General Biology and that professor 109 is Rafael Serrano.
<!-- #endregion -->

The last cell is `show_error`, from Lesson 2: it tries one statement, prints what the database says (or `accepted`),
and undoes it, so the roster stays as it was.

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

<!-- #region -->
The university's rules for the roster's columns, its functional dependencies, one a line:

- `student_id -> student_name`
- `section_id -> {term, course_code, emp_id}`
- `course_code -> title`
- `emp_id -> professor`
- `{student_id, section_id} -> grade`

Read `section_id -> {term, course_code, emp_id}` as: two rows with the same section have the same term, course and
professor. The left side is the dependency's determinant. The last line is the key's own rule: one grade for each
enrollment.

A cell that creates a table runs once. If you run it again, DuckDB says the table already exists: restart the session
and run the lab from the top.
<!-- #endregion -->

## Step 1: Copies in the roster

A course's title is in every row of every section of that course: the roster stores one fact in several rows, as
copies. The next cell counts the copies of each title, the largest counts first.

```python
%%sql
SELECT course_code, title, COUNT(*) AS n
FROM roster
GROUP BY course_code, title
ORDER BY n DESC, course_code
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------------+--------------+----+
| course_code |    title     | n  |
+-------------+--------------+----+
|   MATH2101  |  Calculus I  | 83 |
|   BIOL3101  |   Ecology    | 80 |
|   CHEM3101  | Biochemistry | 79 |
+-------------+--------------+----+
~~~
</details>

The title of MATH2101, Calculus I, is stored in 83 rows. To rename the course, an `UPDATE` has to change all 83; one
that misses some of them leaves copies that disagree. That is the **update anomaly**, and the number of copies is its
size.
<!-- #endregion -->

The university's course PHYS3201, Astronomy, has no section yet. Can the roster record the course? The next cell tries
a row with only the section and the course.

```python
show_error("INSERT INTO roster (section_id, course_code, title) "
           "VALUES (91, 'PHYS3201', 'Astronomy')")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Constraint Error: NOT NULL constraint failed: roster.student_id
~~~
</details>

Refused: `student_id` is part of the key, and a key column is never `NULL`. The roster has a row only for an
enrollment, so a course that no student has taken cannot go in. That is the **insert anomaly**.
<!-- #endregion -->

### Your part: what the roster knows

**(a)** Count, in one row, the different students, courses and professors of the roster. Lesson 4's lab loaded the
university's files with 300 students, 24 courses and 24 professors. Which anomaly explains the difference? Uncomment the
cell, complete it, and run it.

```python
# %%sql
# SELECT COUNT(DISTINCT ____) AS students,
#        COUNT(DISTINCT ____) AS courses,
#        COUNT(DISTINCT ____) AS professors
# FROM roster
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT COUNT(DISTINCT student_id) AS students,
       COUNT(DISTINCT course_code) AS courses,
       COUNT(DISTINCT emp_id) AS professors
FROM roster
~~~

~~~text
+----------+---------+------------+
| students | courses | professors |
+----------+---------+------------+
|   292    |    22   |     20     |
+----------+---------+------------+
~~~

The roster knows 292 students, 22 courses and 20 professors. The other 8 students, 2 courses and 4 professors are in no
enrollment: the students took no section, and the courses and professors have none. The roster cannot hold them,
since each of its rows is an enrollment: the insert anomaly again.
</details>
<!-- #endregion -->

**(b)** Find the three students with the fewest rows, ties broken by `student_id`. What would the roster lose if the
row of one of them were deleted?

```python
# %%sql
# SELECT student_id, COUNT(*) AS n
# FROM roster
# GROUP BY ____
# ORDER BY ____, ____
# LIMIT 3
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT student_id, COUNT(*) AS n
FROM roster
GROUP BY student_id
ORDER BY n, student_id
LIMIT 3
~~~

~~~text
+------------+---+
| student_id | n |
+------------+---+
|    1030    | 1 |
|    1031    | 1 |
|    1110    | 1 |
+------------+---+
~~~

Students 1030, 1031 and 1110 have one row each. Delete the row of student 1030, an enrollment that is dropped, and no
row of the roster says any longer that student 1030 exists or that the student is called Eduardo Vega. One deletion
removes two facts, the enrollment and the student: the **delete anomaly**.
</details>
<!-- #endregion -->

**(c)** The next cell tries three rows. Before you run it, write in a text cell, for each statement, whether the roster
will accept it or refuse it.

```python
show_error("INSERT INTO roster (emp_id, professor) VALUES (125, 'Rosa Pagan')")
show_error("INSERT INTO roster VALUES (1400, 'Noa Pagan', 1, '2025-08', "
           "'BIOL1101', 'Precalculus', 109, 'Rafael Serrano', NULL)")
show_error("INSERT INTO roster VALUES (1037, 'Pablo Marrero', 1, '2025-08', "
           "'BIOL1101', 'General Biology', 109, 'Rafael Serrano', 'A')")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Constraint Error: NOT NULL constraint failed: roster.student_id
accepted
Constraint Error: Duplicate key "student_id: 1037, section_id: 1" violates primary
key constraint.
~~~
</details>

**Which accepted row should a design refuse, and why does the roster not?**
<!-- #endregion -->

<!-- #region -->
<details><summary>Answer</summary>

The first is refused: a new professor with no section has no `student_id`, and the key needs one. The third is refused:
student 1037 is already enrolled in section 1, and the key refuses a repeated enrollment.

The second is accepted, and it should not be. It says that BIOL1101 is Precalculus, while every other row of BIOL1101
says General Biology. The key looks only at `{student_id, section_id}`, and the pair `(1400, 1)` is new, so nothing in
the roster compares one copy of a title with the others.
</details>
<!-- #endregion -->

## Step 2: Testing dependencies

A dependency `X -> Y` holds when any two rows that agree on `X` agree on `Y`. Lesson 2 tested a key on the rows there
are; a dependency is tested the same way: group the rows by `X` and count the different values of `Y` in each group. A
group with more than one refutes the dependency, if the rows are right. The next cell tests
`section_id -> course_code`, the largest counts first, so a refutation would be at the top.

```python
%%sql
SELECT section_id, COUNT(DISTINCT course_code) AS n
FROM roster
GROUP BY section_id
ORDER BY n DESC, section_id
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+---+
| section_id | n |
+------------+---+
|     1      | 1 |
|     2      | 1 |
|     3      | 1 |
+------------+---+
~~~
</details>

The largest count is 1: no section of the roster has two courses, so the test passes. A pass says only that today's
rows agree with the rule.
<!-- #endregion -->

### Your part: four tests

**(a)** Test `course_code -> title`, `emp_id -> professor`, `student_id -> student_name` and
`student_name -> student_id`, one cell for each, in the form of the cell above. Which are refuted?

```python
# %%sql
# SELECT ____, COUNT(DISTINCT ____) AS n
# FROM roster
# GROUP BY ____
# ORDER BY n DESC, ____
# LIMIT 3
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT course_code, COUNT(DISTINCT title) AS n
FROM roster
GROUP BY course_code
ORDER BY n DESC, course_code
LIMIT 3
~~~

~~~text
+-------------+---+
| course_code | n |
+-------------+---+
|   BIOL1101  | 1 |
|   BIOL2101  | 1 |
|   BIOL3101  | 1 |
+-------------+---+
~~~

~~~python
%%sql
SELECT emp_id, COUNT(DISTINCT professor) AS n
FROM roster
GROUP BY emp_id
ORDER BY n DESC, emp_id
LIMIT 3
~~~

~~~text
+--------+---+
| emp_id | n |
+--------+---+
|  101   | 1 |
|  102   | 1 |
|  103   | 1 |
+--------+---+
~~~

~~~python
%%sql
SELECT student_id, COUNT(DISTINCT student_name) AS n
FROM roster
GROUP BY student_id
ORDER BY n DESC, student_id
LIMIT 3
~~~

~~~text
+------------+---+
| student_id | n |
+------------+---+
|    1036    | 2 |
|    1001    | 1 |
|    1002    | 1 |
+------------+---+
~~~

~~~python
%%sql
SELECT student_name, COUNT(DISTINCT student_id) AS n
FROM roster
GROUP BY student_name
ORDER BY n DESC, student_name
LIMIT 3
~~~

~~~text
+---------------+---+
|  student_name | n |
+---------------+---+
|   Ana Rivera  | 2 |
|  Eduardo Vega | 2 |
| Miguel Nieves | 2 |
+---------------+---+
~~~

`course_code -> title` and `emp_id -> professor` pass: their largest count is 1. `student_id -> student_name` is
refuted: student 1036 has two names. `student_name -> student_id` is refuted too: each of the three names shown
belongs to two students.
</details>
<!-- #endregion -->

**(b)** A refutation shows a wrong row or a rule that does not hold. Look at the rows. Count the rows of student 1036 by
term and spelling, and list the students named Ana Rivera. Which refutation comes from wrong rows, and which from a rule
that does not hold?

```python
# %%sql
# SELECT term, student_name, COUNT(*) AS n
# FROM roster
# WHERE student_id = ____
# GROUP BY term, student_name
# ORDER BY term
```

```python
# %%sql
# SELECT DISTINCT student_name, student_id
# FROM roster
# WHERE student_name = ____
# ORDER BY student_id
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT term, student_name, COUNT(*) AS n
FROM roster
WHERE student_id = 1036
GROUP BY term, student_name
ORDER BY term
~~~

~~~text
+---------+--------------+---+
|   term  | student_name | n |
+---------+--------------+---+
| 2025-08 | Danial Lugo  | 3 |
| 2026-01 | Danial Lugo  | 3 |
| 2026-08 | Daniel Lugo  | 3 |
+---------+--------------+---+
~~~

~~~python
%%sql
SELECT DISTINCT student_name, student_id
FROM roster
WHERE student_name = 'Ana Rivera'
ORDER BY student_id
~~~

~~~text
+--------------+------------+
| student_name | student_id |
+--------------+------------+
|  Ana Rivera  |    1025    |
|  Ana Rivera  |    1215    |
+--------------+------------+
~~~

Student 1036 is one person with one name spelled two ways: "Danial Lugo" in the rows of 2025-08 and 2026-01, "Daniel
Lugo" in those of 2026-08. A correction of the name reached the newest copies only. The rows are wrong, and the rule
`student_id -> student_name` still holds.

Ana Rivera is two students, 1025 and 1215, and nothing in the university's rules stops two students from sharing a
name. These rows are right: `student_name -> student_id` is not a rule, and the three rows of its test are three names,
each of two students.
</details>
<!-- #endregion -->

**(c)** Run the test of `emp_id -> professor` again without `LIMIT`, and with a third column, `n_rows`, that counts
the rows of each group. A `%%sql` cell shows 10 rows: predict where the group of `NULL` (shown as `None`) falls, then
change the `ORDER BY` so that it comes first. What is its `n`, and how many rows does it have?

```python
# %%sql
# SELECT emp_id, COUNT(DISTINCT professor) AS n, ____ AS n_rows
# FROM roster
# GROUP BY emp_id
# ORDER BY n DESC, emp_id
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT emp_id, COUNT(DISTINCT professor) AS n, COUNT(*) AS n_rows
FROM roster
GROUP BY emp_id
ORDER BY n DESC, emp_id
~~~

~~~text
+--------+---+--------+
| emp_id | n | n_rows |
+--------+---+--------+
|  101   | 1 |  157   |
|  102   | 1 |  117   |
|  103   | 1 |   34   |
|  104   | 1 |   30   |
|  105   | 1 |   31   |
|  106   | 1 |  100   |
|  107   | 1 |   20   |
|  108   | 1 |   11   |
|  109   | 1 |   88   |
|  110   | 1 |   57   |
+--------+---+--------+
Truncated to displaylimit of 10.
~~~

The result has 21 groups, and a `%%sql` cell shows the first 10. The group of `NULL` is the last: its `n` is 0, the
smallest. To see it, put the smallest counts first:

~~~python
%%sql
SELECT emp_id, COUNT(DISTINCT professor) AS n, COUNT(*) AS n_rows
FROM roster
GROUP BY emp_id
ORDER BY n, emp_id
LIMIT 3
~~~

~~~text
+--------+---+--------+
| emp_id | n | n_rows |
+--------+---+--------+
|  None  | 0 |   57   |
|  101   | 1 |  157   |
|  102   | 1 |  117   |
+--------+---+--------+
~~~

Its `n` is 0 because `COUNT(DISTINCT professor)` skips `NULL`, and these 57 rows have no professor. They are the
enrollments of the sections that have no professor yet. A test that shows the largest counts first with `LIMIT 3`
never shows this group.
</details>
<!-- #endregion -->

**(d)** Does the pass of `course_code -> title` in (a) prove that `course_code -> title` holds?

<!-- #region -->
<details><summary>Answer</summary>

No. The test saw today's 1,388 rows, and a dependency is a rule about every row the university may store. A pass shows
only that no row of today breaks the rule; the next row may. What makes `course_code -> title` a rule is that the
university gives each course one title.
</details>
<!-- #endregion -->

## Step 3: Splitting the roster

The roster is in first normal form (1NF): each column holds one value in each row. It is not in second normal form
(2NF): `student_id -> student_name` and `section_id -> {term, course_code, emp_id}` depend on part of the key, and the
first of them is enough to break it. Its two other dependencies, `course_code -> title` and `emp_id -> professor`, go
from a non-key column to another, which breaks third normal form (3NF). Split on each of these four dependencies, the
roster becomes five of Lesson 4's tables, with the columns the roster has, each determinant left behind as a foreign
key:

~~~text
students(student_id PK, name)
courses(course_code PK, title)
professors(emp_id PK, name)
sections(section_id PK, term, course_code FK -> courses, emp_id FK -> professors)
enrollments(student_id PK FK -> students, section_id PK FK -> sections, grade)
~~~

The next cell makes `students`.

```python
%%sql
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name       VARCHAR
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
+-------------+-------------+------+------+---------+-------+
~~~
</details>
<!-- #endregion -->

`SELECT DISTINCT` gives each different row once, so `SELECT DISTINCT student_id, student_name` should give one row for
each student. The next cell tries it with `show_error`.

```python
show_error("INSERT INTO students "
           "SELECT DISTINCT student_id, student_name FROM roster")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Constraint Error: PRIMARY KEY or UNIQUE constraint violation: duplicate key "1036"
~~~
</details>

Refused. Student 1036 has two spellings, so `SELECT DISTINCT` gives two rows with the key 1036, and the key of
`students` refuses the second. The roster accepted the copies that disagree; `students`, keyed by `student_id`, has room
for one name.
<!-- #endregion -->

The next cell makes the copies agree, with the correction the registrar made: an `UPDATE` writes "Daniel Lugo" in every
row of student 1036. Then it fills `students` and counts its rows.

```python
%%sql
UPDATE roster SET student_name = 'Daniel Lugo' WHERE student_id = 1036;
INSERT INTO students SELECT DISTINCT student_id, student_name FROM roster;
SELECT COUNT(*) AS n FROM students
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-----+
|  n  |
+-----+
| 292 |
+-----+
~~~
</details>

One row for each of the roster's 292 students. Each student's name is now in one row of `students`, so the next
correction of a name changes one row.
<!-- #endregion -->

### Your part: the other four tables

**(a)** Write `courses`, `professors`, `sections` and `enrollments` with their keys, each after the tables it points to:
`courses` and `professors` before `sections`, and `sections` before `enrollments`. Uncomment the cell, complete it, and
run it.

```python
# %%sql
# CREATE TABLE courses (
#     course_code VARCHAR ____,
#     title       VARCHAR
# );
# CREATE TABLE professors (
#     emp_id INTEGER ____,
#     name   VARCHAR
# );
# CREATE TABLE sections (
#     section_id  INTEGER PRIMARY KEY,
#     term        VARCHAR,
#     course_code VARCHAR,
#     emp_id      INTEGER,
#     FOREIGN KEY (____) REFERENCES ____ (____),
#     FOREIGN KEY (____) REFERENCES ____ (____)
# );
# CREATE TABLE enrollments (
#     student_id INTEGER,
#     section_id INTEGER,
#     grade      VARCHAR,
#     PRIMARY KEY (____),
#     FOREIGN KEY (____) REFERENCES ____ (____),
#     FOREIGN KEY (____) REFERENCES ____ (____)
# );
# DESCRIBE enrollments
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
CREATE TABLE courses (
    course_code VARCHAR PRIMARY KEY,
    title       VARCHAR
);
CREATE TABLE professors (
    emp_id INTEGER PRIMARY KEY,
    name   VARCHAR
);
CREATE TABLE sections (
    section_id  INTEGER PRIMARY KEY,
    term        VARCHAR,
    course_code VARCHAR,
    emp_id      INTEGER,
    FOREIGN KEY (course_code) REFERENCES courses (course_code),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
CREATE TABLE enrollments (
    student_id INTEGER,
    section_id INTEGER,
    grade      VARCHAR,
    PRIMARY KEY (student_id, section_id),
    FOREIGN KEY (student_id) REFERENCES students (student_id),
    FOREIGN KEY (section_id) REFERENCES sections (section_id)
);
DESCRIBE enrollments
~~~

~~~text
+-------------+-------------+------+------+---------+-------+
| column_name | column_type | null | key  | default | extra |
+-------------+-------------+------+------+---------+-------+
|  student_id |   INTEGER   |  NO  | PRI  |   None  |  None |
|  section_id |   INTEGER   |  NO  | PRI  |   None  |  None |
|    grade    |   VARCHAR   | YES  | None |   None  |  None |
+-------------+-------------+------+------+---------+-------+
~~~

`sections` keeps `course_code` and `emp_id`, the determinants of the two dependencies split off, as foreign keys.
`enrollments` keeps the roster's key and `grade`, the one column that depends on the whole key.
</details>
<!-- #endregion -->

**(b)** Before you fill `professors`, try it without a `WHERE`:

```python
# show_error("INSERT INTO professors SELECT DISTINCT emp_id, professor FROM roster")
```

Why does the statement that fills `professors` need `WHERE emp_id IS NOT NULL`?

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
show_error("INSERT INTO professors SELECT DISTINCT emp_id, professor FROM roster")
~~~

~~~text
Constraint Error: NOT NULL constraint failed: professors.emp_id
~~~

The rows of the sections with no professor yet have `NULL` in `emp_id`, so `SELECT DISTINCT` gives one row whose
`emp_id` is `NULL`, and a key is never `NULL`. That row is no professor: `WHERE emp_id IS NOT NULL` leaves it out.
</details>
<!-- #endregion -->

Now fill the four tables with `INSERT INTO ... SELECT DISTINCT ...` from the roster, one cell each, in the order you
created them. When the last statement of a `%%sql` cell is an `INSERT`, the cell shows how many rows went in, as
`Count`.

```python
# %%sql
# INSERT INTO courses SELECT DISTINCT ____ FROM roster
```

```python
# %%sql
# INSERT INTO professors SELECT DISTINCT emp_id, professor FROM roster WHERE ____
```

```python
# %%sql
# INSERT INTO sections SELECT DISTINCT ____ FROM roster
```

```python
# %%sql
# INSERT INTO enrollments SELECT ____ FROM roster
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
INSERT INTO courses SELECT DISTINCT course_code, title FROM roster
~~~

~~~text
+-------+
| Count |
+-------+
|   22  |
+-------+
~~~

~~~python
%%sql
INSERT INTO professors SELECT DISTINCT emp_id, professor FROM roster WHERE emp_id IS NOT NULL
~~~

~~~text
+-------+
| Count |
+-------+
|   20  |
+-------+
~~~

~~~python
%%sql
INSERT INTO sections SELECT DISTINCT section_id, term, course_code, emp_id FROM roster
~~~

~~~text
+-------+
| Count |
+-------+
|   90  |
+-------+
~~~

~~~python
%%sql
INSERT INTO enrollments SELECT student_id, section_id, grade FROM roster
~~~

~~~text
+-------+
| Count |
+-------+
|  1388 |
+-------+
~~~

With the 292 rows of `students`: 22 courses, 20 professors, 90 sections and 1,388 enrollments. Each key accepted
every row, so the copies of each title and of each professor's name agreed: `SELECT DISTINCT` gave one row for each
course and each professor. `enrollments` needs no `DISTINCT`: each row of the roster is one enrollment. The title of
Calculus I is now in one row of `courses`.
</details>
<!-- #endregion -->

**(c)** Before the `UPDATE`, in how many rows of the roster was the name of student 1036? In how many is it now, and in
how many rows of `students`?

```python
# %%sql
# SELECT student_name, COUNT(*) AS n
# FROM roster
# WHERE student_id = ____
# GROUP BY student_name
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT student_name, COUNT(*) AS n
FROM roster
WHERE student_id = 1036
GROUP BY student_name
~~~

~~~text
+--------------+---+
| student_name | n |
+--------------+---+
| Daniel Lugo  | 9 |
+--------------+---+
~~~

In nine rows, the three of each term in (b) of Step 2. The `UPDATE` changed 6 of them, the ones with the old
spelling. Now the name is in the same nine rows of the roster, with one spelling, and in one row of `students`.
</details>
<!-- #endregion -->

## Your Turn

<!-- #region -->
Exercise 1 joins the tables of Step 3. If your cells of Step 3 did not run, copy its solutions into them and run them,
in order, before you start.

A **join** puts back what a split took apart. `SELECT ... FROM a JOIN b ON a.x = b.x` pairs each row of `a` with each
row of `b` that has the same `x`. A column that is in both tables is written `table.column`.
<!-- #endregion -->

### Exercise 1: Put it back with joins

**(a)** Join `enrollments` with `students` on `student_id`. How many rows does the join have, against the roster's
1,388?

**(b)** Join `sections` with `professors` on `emp_id`, and `sections` with `courses` on `course_code`. How many rows
has each join? Which sections does the first one leave out, and how many of the roster's rows are theirs?

**(c)** Why does each enrollment come back exactly once in (a), and what does the count of (a) confirm?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** The join gives each enrollment its student's name back. DuckDB calls the second `student_id` `student_id_1`.

~~~python
%%sql
SELECT *
FROM enrollments JOIN students ON enrollments.student_id = students.student_id
ORDER BY enrollments.student_id, enrollments.section_id
LIMIT 3
~~~

~~~text
+------------+------------+-------+--------------+-------------+
| student_id | section_id | grade | student_id_1 |     name    |
+------------+------------+-------+--------------+-------------+
|    1001    |     2      |   A   |     1001     | Daniel Cruz |
|    1001    |     8      |   B   |     1001     | Daniel Cruz |
|    1001    |     28     |   A   |     1001     | Daniel Cruz |
+------------+------------+-------+--------------+-------------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM enrollments JOIN students ON enrollments.student_id = students.student_id
~~~

~~~text
+------+
|  n   |
+------+
| 1388 |
+------+
~~~

**(b)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM sections JOIN professors ON sections.emp_id = professors.emp_id
~~~

~~~text
+----+
| n  |
+----+
| 86 |
+----+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM sections JOIN courses ON sections.course_code = courses.course_code
~~~

~~~text
+----+
| n  |
+----+
| 90 |
+----+
~~~

The join with `courses` gives back all 90 sections; the join with `professors`, 86. The four it leaves out have `NULL`
in `emp_id`, and a `NULL` is equal to no value, so those sections find no partner. Their rows in the roster:

~~~python
%%sql
SELECT section_id, COUNT(*) AS n_rows
FROM roster
WHERE emp_id IS NULL
GROUP BY section_id
ORDER BY section_id
~~~

~~~text
+------------+--------+
| section_id | n_rows |
+------------+--------+
|     67     |   13   |
|     70     |   11   |
|     86     |   16   |
|     87     |   17   |
+------------+--------+
~~~

Sections 67, 70, 86 and 87, with 57 of the roster's rows: the rows whose `NULL` group Step 2 found. A join that keeps
them is Lesson 11's.

**(c)** `student_id` is the key of `students`, so no two of its rows share a `student_id`, and every enrollment has a
`student_id` that is in `students` (its foreign key says so). Each enrollment finds exactly one partner. The count,
1,388, agrees with the roster's. The count alone would not show that each enrollment came back once: a join that lost
one row and doubled another would have the same count. The keys show it.
</details>
<!-- #endregion -->

### Exercise 2: A split that adds rows

Take the roster's columns `(student_id, section_id, course_code)`, 1,388 rows, and split them another way, on
`course_code`.

**(a)** Write two tables with no keys,

```text
took(student_id, course_code)
offered(course_code, section_id)
```

and fill each from the roster with `SELECT DISTINCT`. How many rows has each? Why has `took` fewer than 1,388?

**(b)** Join `took` and `offered` on `course_code`. How many rows does the join have? How many for student 1036, who
has nine rows in the roster?

**(c)** Which column would have to be a key of one of the parts for the join to give the rows back, and why is it not?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
CREATE TABLE took (student_id INTEGER, course_code VARCHAR);
CREATE TABLE offered (course_code VARCHAR, section_id INTEGER);
INSERT INTO took SELECT DISTINCT student_id, course_code FROM roster
~~~

~~~text
+-------+
| Count |
+-------+
|  1379 |
+-------+
~~~

~~~python
%%sql
INSERT INTO offered SELECT DISTINCT course_code, section_id FROM roster
~~~

~~~text
+-------+
| Count |
+-------+
|   90  |
+-------+
~~~

`took` has 1,379 rows, 9 fewer than the roster: some students took a course twice, in two sections, and
`SELECT DISTINCT` keeps each pair `(student_id, course_code)` once. The repeated pairs, the largest counts first:

~~~python
%%sql
SELECT student_id, course_code, COUNT(*) AS n
FROM roster
GROUP BY student_id, course_code
ORDER BY n DESC, student_id, course_code
LIMIT 9
~~~

~~~text
+------------+-------------+---+
| student_id | course_code | n |
+------------+-------------+---+
|    1024    |   CHEM3101  | 2 |
|    1028    |   CHEM1101  | 2 |
|    1034    |   CHEM3101  | 2 |
|    1133    |   COMP3201  | 2 |
|    1169    |   MATH3101  | 2 |
|    1185    |   COMP2101  | 2 |
|    1205    |   CHEM2101  | 2 |
|    1275    |   PHYS2101  | 2 |
|    1282    |   COMP1101  | 2 |
+------------+-------------+---+
~~~

Nine pairs appear twice, and each of them is one row of the roster that `took` does not have. Since 1,388 - 1,379 = 9,
there is no other repeated pair.

**(b)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM took JOIN offered ON took.course_code = offered.course_code
~~~

~~~text
+------+
|  n   |
+------+
| 5822 |
+------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM took JOIN offered ON took.course_code = offered.course_code
WHERE took.student_id = 1036
~~~

~~~text
+----+
| n  |
+----+
| 38 |
+----+
~~~

The join has 5,822 rows, against the 1,388 it should give back, and 38 for student 1036, who has nine. Each row of
`took` pairs with every section of its course, the ones the student was in and the ones they were not.

**(c)** `course_code`, the column the parts share. If it were the key of `offered`, each course would have one
section, and each row of `took` would find one partner. It is a key of neither part: a course can have several sections
(MATH2101 has five), and several students take it. Joined on `section_id`, the key of `sections`, as in Step 3 and Exercise 1, the split
adds nothing.
</details>
<!-- #endregion -->

## Summary

- The roster stores each fact in copies: the title of Calculus I is in 83 rows. Copies bring three anomalies. An update
  has to reach every copy (the correction of student 1036's name reached three of nine rows). An insert needs a whole
  enrollment (a course with no section cannot go in). A delete can take the last copy of a fact (student 1030's one
  row).
- A dependency `X -> Y` is tested like a key: `GROUP BY X` and `COUNT(DISTINCT Y)`. A count above 1 refutes it, if the
  rows are right: student 1036's two names were wrong rows; the two students named Ana Rivera showed that
  `student_name -> student_id` is no rule. A pass proves nothing about the rows to come. `COUNT(DISTINCT)` skips
  `NULL`, so the sections with no professor are a group with `n` 0.
- The roster is in 1NF and not in 2NF: `student_id -> student_name` and `section_id -> {term, course_code, emp_id}`
  depend on part of the key; `course_code -> title` and `emp_id -> professor` break 3NF. Split on each dependency, it
  becomes five of Lesson 4's tables, filled with `SELECT DISTINCT`. The key of `students` refused the two spellings until
  an `UPDATE` made them agree.
- A join on a key puts the split back: 1,388 enrollments with their students. A `NULL` finds no partner, so the join of
  `sections` with `professors` leaves out four sections. A split on a column that is a key of neither part adds rows:
  5,822 from 1,388.
- Lesson 6 asks what a split costs the queries that read the tables, and when to keep copies on purpose.

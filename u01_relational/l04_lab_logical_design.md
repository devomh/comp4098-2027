---
title: "Lab: Logical Design: From an ER Diagram to Tables and Keys"
unit: "I"
lesson: 4
type: lab
tags: [logical design, schema, primary key, foreign key, junction table, CREATE TABLE, SQL, university, duckdb]
difficulty: introductory
duration: "80 mins"
---

# Lab: Logical Design: From an ER Diagram to Tables and Keys

**Goal:** write the university's diagram as tables with their keys, fill them from the files, and try rows against
them: which rows the keys refuse, and which they accept although the diagram forbids them. This lab goes with the
concept page [Logical Design: From an ER Diagram to Tables and Keys](l04_concept_logical_design.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Steps 1 and 2 write six of the university's tables, Step 3 writes a junction table, and the three exercises of *Your Turn* take three more questions of the diagram. Before a cell that tries rows, write in a text cell whether each statement will be accepted or refused; then run it. A cell that creates a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top. In class you run Setup, Step 1 and Step 2; Step 3 and *Your Turn* are for afterwards.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u01_relational/l04_lab_logical_design.ipynb)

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

The third cell loads each of the seven files as a table whose name ends in `_file`: `students_file`,
`sections_file` and so on. These tables declare no key: they hold the rows as the files have them. On Colab the
files come from the course's site.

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
    con.read_csv(str(path)).create(f"{name}_file")
    print(f"{name}_file".ljust(20), con.sql(f"SELECT COUNT(*) FROM {name}_file").fetchone()[0], "rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
departments_file     6 rows
professors_file      24 rows
courses_file         24 rows
students_file        300 rows
sections_file        90 rows
enrollments_file     1388 rows
student_phones_file  149 rows
~~~
</details>

Seven tables with the files' rows. The tables this lab writes, with keys, take the model's names, without `_file`, and
get their rows from these.
<!-- #endregion -->

The fourth cell defines Lesson 2's `show_error(sql)`. It tries one statement, prints `accepted` or the database's
message, and then undoes the statement, so the tables stay as they were. It prints nothing.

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
Lesson 3 drew the university as a diagram. Its six lines, and where this lab writes each one:

- `DEPARTMENT ||..o{ PROFESSOR : employs`: Step 1, the foreign key `professors.dept_id`.
- `PROFESSOR |o..o{ SECTION : teaches`: Step 1, `sections.emp_id`; Step 3 gives a section two professors.
- `COURSE ||..o{ SECTION : offers`: Step 1, `sections.course_code`.
- `STUDENT }o..o{ SECTION : enrolls`: the junction table `enrollments`, in
  [section 2 of the concept page](l04_concept_logical_design.qmd). Here it stays a file.
- `COURSE }o..o| COURSE : requires`: Exercise 1.
- `PROFESSOR |o..o| DEPARTMENT : chairs`: Exercise 2. No file holds it.

The boxes, the key first: DEPARTMENT (`dept_id`, `name`, `building`); PROFESSOR (`emp_id`, `name`); COURSE
(`course_code`, `title`, `credits`); SECTION (`section_id`, `term`, `capacity`, `/seats_left`); STUDENT
(`student_id`, `name (first, last)`, `email`, `dob`, `/age`, `{phone (number, type)}`). The line `enrolls` has
`enrolled_on` and `grade`.
<!-- #endregion -->

## Step 1: Departments, professors, sections

`employs` is a 1:N line: a department employs many professors, and a professor works in one department. Its foreign
key goes in the table of the many side, `professors`, and points to `departments`. A foreign key points to a table
that exists, so the cell writes `departments` first.

```python
%%sql
CREATE TABLE departments (
    dept_id  INTEGER PRIMARY KEY,
    name     VARCHAR,
    building VARCHAR
);
CREATE TABLE professors (
    emp_id  INTEGER PRIMARY KEY,
    name    VARCHAR,
    dept_id INTEGER,
    FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
);
DESCRIBE professors
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------------+-------------+------+------+---------+-------+
| column_name | column_type | null | key  | default | extra |
+-------------+-------------+------+------+---------+-------+
|    emp_id   |   INTEGER   |  NO  | PRI  |   None  |  None |
|     name    |   VARCHAR   | YES  | None |   None  |  None |
|   dept_id   |   INTEGER   | YES  | None |   None  |  None |
+-------------+-------------+------+------+---------+-------+
~~~
</details>

`emp_id` is the primary key (`PRI`), and its `null` is `NO`: a primary key refuses `NULL`. `DESCRIBE` does not show
the foreign key: `dept_id` looks like any other column, and its `null` is `YES`. The cell itself is where to read it.
<!-- #endregion -->

The next cell fills the two tables from the files, `departments` first: each professor's `dept_id` must find its
department.

```python
for name in ["departments", "professors"]:      # the order matters
    con.execute(f"INSERT INTO {name} SELECT * FROM {name}_file")
    print(f"{name:12}", con.sql(f"SELECT COUNT(*) FROM {name}").fetchone()[0], "rows accepted")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
departments  6 rows accepted
professors   24 rows accepted
~~~
</details>

Every row is accepted: each `dept_id` in `professors_file` is one of the six departments.
<!-- #endregion -->

Now three rows the files do not have: a professor of department 99, a professor with no department (`NULL`), and a
department, Statistics, with no professor yet. Write your prediction for each, then run the cell.

```python
show_error("INSERT INTO professors VALUES (125, 'Rosa Pagan', 99)")
show_error("INSERT INTO professors VALUES (125, 'Rosa Pagan', NULL)")
show_error("INSERT INTO departments VALUES (70, 'Statistics', 'Science Hall')")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Constraint Error: Violates foreign key constraint because key "dept_id: 99" does not
exist in the referenced table
accepted
accepted
~~~
</details>

- There is no department 99, and the foreign key refuses the professor. The message names the column and the value.
- The professor with `NULL` is accepted: the foreign key does not check a `NULL`. Yet the line has `||` beside
  DEPARTMENT: a professor works in exactly one department, at least one and at most one. The keys hold the "at most":
  a professor has one row, by the primary key, and the row has one `dept_id`. The "at least one" needs a rule of
  Lesson 7.
- The department with no professor is accepted, and the line agrees: `o{` beside PROFESSOR, zero or more. There is
  nothing for a key to hold.
<!-- #endregion -->

### Your part: courses and sections

**(a)** The next cell gives `courses` and `sections` with their columns and types, in the files' order. `courses`
leaves out `prereq_code`: the file's 24 rows go in with one `INSERT`, and DuckDB refuses rows that point to rows of the
same statement ([section 2 of the concept page](l04_concept_logical_design.qmd#c2-sql)). Exercise 1 does `requires`
another way. Write the keys: the primary key of each table, and the foreign keys
of `offers` and `teaches`. Uncomment the cell, complete it, and run it.

```python
# %%sql
# CREATE TABLE courses (
#     course_code VARCHAR ____,
#     title       VARCHAR,
#     credits     INTEGER
# );
# CREATE TABLE sections (
#     section_id  INTEGER ____,
#     course_code VARCHAR,
#     term        VARCHAR,
#     emp_id      INTEGER,
#     capacity    INTEGER,
#     FOREIGN KEY (____) REFERENCES ____ (____),
#     FOREIGN KEY (____) REFERENCES ____ (____)
# );
# DESCRIBE sections
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
CREATE TABLE courses (
    course_code VARCHAR PRIMARY KEY,
    title       VARCHAR,
    credits     INTEGER
);
CREATE TABLE sections (
    section_id  INTEGER PRIMARY KEY,
    course_code VARCHAR,
    term        VARCHAR,
    emp_id      INTEGER,
    capacity    INTEGER,
    FOREIGN KEY (course_code) REFERENCES courses (course_code),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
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

`sections` is the many side of two lines, so it holds two foreign keys: `course_code` for `offers`, pointing to
`courses`, and `emp_id` for `teaches`, pointing to `professors`. Both are 1:N lines, and each puts one column in the
table of its many side.
</details>
<!-- #endregion -->

**Before going on.** Run the next cell whatever your cell did: it makes the two tables the rest of the lab needs. Its
first two statements remove any `courses` and `sections` your cell made; `DROP TABLE` is Lesson 7's.

```python
%%sql
DROP TABLE IF EXISTS sections;
DROP TABLE IF EXISTS courses;
CREATE TABLE courses (
    course_code VARCHAR PRIMARY KEY,
    title       VARCHAR,
    credits     INTEGER
);
CREATE TABLE sections (
    section_id  INTEGER PRIMARY KEY,
    course_code VARCHAR,
    term        VARCHAR,
    emp_id      INTEGER,
    capacity    INTEGER,
    FOREIGN KEY (course_code) REFERENCES courses (course_code),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
DESCRIBE sections
```

<!-- #region -->
<details><summary>Expected output</summary>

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
</details>

The keys are the solution's, whatever your cell wrote.
<!-- #endregion -->

The next cell fills them, `courses` first, since `sections` points to it.

```python
con.execute("INSERT INTO courses SELECT course_code, title, credits FROM courses_file")
con.execute("INSERT INTO sections SELECT * FROM sections_file")
for name in ["courses", "sections"]:
    print(f"{name:12}", con.sql(f"SELECT COUNT(*) FROM {name}").fetchone()[0], "rows accepted")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
courses      24 rows accepted
sections     90 rows accepted
~~~
</details>

Every row is accepted: each `course_code` in `sections_file` is a course, and each `emp_id` is a professor or `NULL`.
<!-- #endregion -->

**(b)** Before you predict, look in the `_file` tables: is there a course COMP9999? What is the largest `section_id`?

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM courses_file
# WHERE course_code = ____
```

```python
# %%sql
# SELECT ____ AS last
# FROM sections_file
```

Write your prediction for each of the three statements, then run the cell.

```python
show_error("INSERT INTO sections VALUES (91, 'COMP9999', '2027-01', 101, 30)")
show_error("INSERT INTO sections VALUES (91, 'COMP3201', '2027-01', NULL, 30)")
show_error("INSERT INTO courses VALUES ('COMP3201', 'Databases II', 3)")
```

**(c)** Why must `courses` exist before `sections`? Write the answer in a text cell.

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(b)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM courses_file
WHERE course_code = 'COMP9999'
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

~~~python
%%sql
SELECT MAX(section_id) AS last
FROM sections_file
~~~

~~~text
+------+
| last |
+------+
|  90  |
+------+
~~~

The three statements:

~~~text
Constraint Error: Violates foreign key constraint because key "course_code:
COMP9999" does not exist in the referenced table
accepted
Constraint Error: Duplicate key "course_code: COMP3201" violates primary key
constraint.
~~~

- Refused: there is no course COMP9999, and the foreign key on `course_code` refuses the section.
- Accepted: section 91 is new, since the largest is 90, and its professor is `NULL`. That is the `o` of `|o` beside
  PROFESSOR: a section may have no professor.
- Refused: COMP3201 is a course already, and the primary key of `courses` refuses a second row for it.

**(c)** A foreign key points to a table that exists, with a declared key: `sections` names
`courses (course_code)` in its definition. The rows follow the same order: a section's `course_code` must find its
course.
</details>
<!-- #endregion -->

## Step 2: Students and their telephones

STUDENT's box has a composite attribute, `name (first, last)`, a derived one, `/age`, and a multivalued one,
`{phone (number, type)}`. The files keep `name` whole, since no part is used apart, so `students` has one `name`
column. A derived attribute becomes no column: an age is computed from `dob` when it is needed. The multivalued
attribute becomes a table of its own, `student_phones`, keyed by the owner's key with the value: the pair
`(student_id, phone_number)`.

```python
%%sql
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name       VARCHAR,
    email      VARCHAR,
    dob        DATE
);
CREATE TABLE student_phones (
    student_id   INTEGER,
    phone_number VARCHAR,
    phone_type   VARCHAR,
    PRIMARY KEY (student_id, phone_number),
    FOREIGN KEY (student_id) REFERENCES students (student_id)
);
DESCRIBE student_phones
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+--------------+-------------+------+------+---------+-------+
| column_name  | column_type | null | key  | default | extra |
+--------------+-------------+------+------+---------+-------+
|  student_id  |   INTEGER   |  NO  | PRI  |   None  |  None |
| phone_number |   VARCHAR   |  NO  | PRI  |   None  |  None |
|  phone_type  |   VARCHAR   | YES  | None |   None  |  None |
+--------------+-------------+------+------+---------+-------+
~~~
</details>

Both columns of the pair show `PRI`: the primary key has two columns, declared on its own line after the columns, and
neither may be `NULL`. A student may have several rows, one for each number; what the key refuses is the same number
twice for one student.
<!-- #endregion -->

The next cell fills the two tables, `students` first.

```python
for name in ["students", "student_phones"]:
    con.execute(f"INSERT INTO {name} SELECT * FROM {name}_file")
    print(f"{name:15}", con.sql(f"SELECT COUNT(*) FROM {name}").fetchone()[0], "rows accepted")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
students        300 rows accepted
student_phones  149 rows accepted
~~~
</details>

Every row is accepted: each `student_id` in `student_phones_file` is a student, and no pair repeats.
<!-- #endregion -->

The key is the pair, so nothing stops two students from having the same number. The next cell counts the rows of each
number, the largest counts first.

```python
%%sql
SELECT phone_number, COUNT(*) AS n
FROM student_phones
GROUP BY phone_number
ORDER BY n DESC, phone_number
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+--------------+---+
| phone_number | n |
+--------------+---+
| 787-555-0135 | 2 |
| 939-555-0157 | 2 |
| 787-555-0100 | 1 |
+--------------+---+
~~~
</details>

Two numbers, 787-555-0135 and 939-555-0157, have two rows each, and every other number has one. The two rows of a
number belong to two different students: the primary key allows it, since the pairs differ.
<!-- #endregion -->

### Your part: counting and trying telephones

**(a)** Find the student with the most telephones, ties broken by `student_id`. Then count the rows of
`student_phones` with `COUNT(*)` and its students with `COUNT(DISTINCT student_id)`: how many students have two
telephones?

```python
# %%sql
# SELECT student_id, COUNT(*) AS n
# FROM student_phones
# GROUP BY ____
# ORDER BY ____
# LIMIT 1
```

```python
# %%sql
# SELECT COUNT(*) AS n_rows, ____ AS n_students
# FROM student_phones
```

**(b)** Look up the telephones of students 1001 and 1002 in `student_phones_file`, and the largest `student_id` in
`students_file`. Then write your prediction for each statement, and run the third cell.

```python
# %%sql
# SELECT student_id, phone_number, phone_type
# FROM student_phones_file
# WHERE ____
# ORDER BY student_id, phone_number
```

```python
# %%sql
# SELECT ____ AS last
# FROM students_file
```

```python
show_error("INSERT INTO student_phones VALUES (1001, '939-555-0157', 'mobile')")
show_error("INSERT INTO student_phones VALUES (1002, '787-555-0999', 'mobile')")
show_error("INSERT INTO student_phones VALUES (1400, '787-555-0998', 'mobile')")
```

**(c)** The university wants to keep who pays each number's bill. Find the rows of 787-555-0135. In how many rows
would its payer be written? What can go wrong, and what tables would hold the payer instead?

```python
# %%sql
# SELECT phone_number, student_id, phone_type
# FROM student_phones
# WHERE phone_number = ____
# ORDER BY student_id
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT student_id, COUNT(*) AS n
FROM student_phones
GROUP BY student_id
ORDER BY n DESC, student_id
LIMIT 1
~~~

~~~text
+------------+---+
| student_id | n |
+------------+---+
|    1002    | 2 |
+------------+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n_rows, COUNT(DISTINCT student_id) AS n_students
FROM student_phones
~~~

~~~text
+--------+------------+
| n_rows | n_students |
+--------+------------+
|  149   |    122     |
+--------+------------+
~~~

Student 1002 has 2 telephones, and other students tie with it: `student_id` breaks the tie. No student has more than
2, so each of the 122 students has one row or two, and the rows beyond one each are 149 - 122 = 27: 27 students
have two telephones.

**(b)**

~~~python
%%sql
SELECT student_id, phone_number, phone_type
FROM student_phones_file
WHERE student_id = 1001 OR student_id = 1002
ORDER BY student_id, phone_number
~~~

~~~text
+------------+--------------+------------+
| student_id | phone_number | phone_type |
+------------+--------------+------------+
|    1001    | 939-555-0157 |    home    |
|    1002    | 787-555-0179 |    home    |
|    1002    | 939-555-0129 |   mobile   |
+------------+--------------+------------+
~~~

~~~python
%%sql
SELECT MAX(student_id) AS last
FROM students_file
~~~

~~~text
+------+
| last |
+------+
| 1300 |
+------+
~~~

The three statements:

~~~text
Constraint Error: Duplicate key "student_id: 1001, phone_number: 939-555-0157"
violates primary key constraint.
accepted
Constraint Error: Violates foreign key constraint because key "student_id: 1400"
does not exist in the referenced table
~~~

- Refused: student 1001 has 939-555-0157 already. The type differs, but the key is the pair, and the pair repeats.
- Accepted: a third number for student 1002. No key limits how many telephones a student has.
- Refused: there is no student 1400, since the largest is 1300, and the foreign key refuses the row.

**(c)**

~~~python
%%sql
SELECT phone_number, student_id, phone_type
FROM student_phones
WHERE phone_number = '787-555-0135'
ORDER BY student_id
~~~

~~~text
+--------------+------------+------------+
| phone_number | student_id | phone_type |
+--------------+------------+------------+
| 787-555-0135 |    1042    |    home    |
| 787-555-0135 |    1071    |    home    |
+--------------+------------+------------+
~~~

In two rows, those of students 1042 and 1071, and the two copies can disagree: one row could say one payer and the
other row another. A telephone with facts of its own becomes an entity type, with a table of its own:
`phones(phone_number PK, phone_type, payer)` and
`student_phones(student_id PK FK -> students, phone_number PK FK -> phones)`. The payer is then written once.
</details>
<!-- #endregion -->

## Step 3: Two professors for section 74

`teaches` is a 1:N line, `PROFESSOR |o..o{ SECTION`, so `sections` holds it in one column, `emp_id`. Section 74
(COMP3201, `2026-08`, professor 101) is now to be taught by professor 122 too. The cell tries a second row for it.

```python
show_error("INSERT INTO sections VALUES (74, 'COMP3201', '2026-08', 122, 13)")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Constraint Error: Duplicate key "section_id: 74" violates primary key constraint.
~~~
</details>

The primary key refuses it: section 74 has its row, and the row has room for one `emp_id`. With two professors for a
section, `teaches` is no longer 1:N but M:N.
<!-- #endregion -->

A M:N line becomes a junction table, keyed by its two foreign keys. The cell writes `teaching` and fills it with the
pairs that `sections` holds.

```python
%%sql
CREATE TABLE teaching (
    section_id INTEGER,
    emp_id     INTEGER,
    PRIMARY KEY (section_id, emp_id),
    FOREIGN KEY (section_id) REFERENCES sections (section_id),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
INSERT INTO teaching
SELECT section_id, emp_id FROM sections WHERE emp_id IS NOT NULL;
SELECT COUNT(*) AS n FROM teaching
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+----+
| n  |
+----+
| 86 |
+----+
~~~
</details>

`teaching` holds 86 pairs, one for each row it copied from `sections`. Part (a) below asks why not 90.
<!-- #endregion -->

The next cell gives section 74 its second professor.

```python
%%sql
INSERT INTO teaching VALUES (74, 122);
SELECT section_id, emp_id
FROM teaching
WHERE section_id = 74
ORDER BY emp_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+--------+
| section_id | emp_id |
+------------+--------+
|     74     |  101   |
|     74     |  122   |
+------------+--------+
~~~
</details>

The pair (74, 122) is accepted: the key is the pair, and this pair is new. Section 74 now has two rows in `teaching`,
one for each professor, where `sections` had room for one.
<!-- #endregion -->

### Your part: what the junction table holds

**(a)** Why does `teaching` have fewer rows than `sections`? Count to check.

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM sections
# WHERE ____
```

**(b)** Look up the largest `emp_id` in `professors_file`, and section 86's professor in `sections_file`. Then write
your prediction for each statement, and run the third cell.

```python
# %%sql
# SELECT ____ AS last
# FROM professors_file
```

```python
# %%sql
# SELECT section_id, emp_id
# FROM sections_file
# WHERE ____
```

```python
show_error("INSERT INTO teaching VALUES (74, 122)")
show_error("INSERT INTO teaching VALUES (74, 130)")
show_error("INSERT INTO teaching VALUES (86, 122)")
```

**(c)** Run the next cell. Who teaches section 74, according to `sections`, and according to `teaching`?

```python
%%sql
SELECT section_id, emp_id FROM sections WHERE section_id = 74
```

**(d)** What should become of `sections.emp_id`, and what is the new line of `teaches`?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM sections
WHERE emp_id IS NULL
~~~

~~~text
+---+
| n |
+---+
| 4 |
+---+
~~~

The 4 sections with no professor have no pair: 90 - 4 = 86. The cell copied only the rows whose `emp_id` is not `NULL`,
and a row of `teaching` with a `NULL` would be refused anyway, since every column of a primary key refuses `NULL`.

**(b)**

~~~python
%%sql
SELECT MAX(emp_id) AS last
FROM professors_file
~~~

~~~text
+------+
| last |
+------+
| 124  |
+------+
~~~

~~~python
%%sql
SELECT section_id, emp_id
FROM sections_file
WHERE section_id = 86
~~~

~~~text
+------------+--------+
| section_id | emp_id |
+------------+--------+
|     86     |  None  |
+------------+--------+
~~~

`None` is how a `NULL` shows: section 86 has no professor. The three statements:

~~~text
Constraint Error: Duplicate key "section_id: 74, emp_id: 122" violates primary key
constraint.
Constraint Error: Violates foreign key constraint because key "emp_id: 130" does not
exist in the referenced table
accepted
~~~

- Refused: the pair (74, 122) is there already: the cell before (a) inserted it.
- Refused: there is no professor 130, since the largest `emp_id` is 124.
- Accepted: section 86 had no professor, and the pair is new.

**(c)**

~~~text
+------------+--------+
| section_id | emp_id |
+------------+--------+
|     74     |  101   |
+------------+--------+
~~~

`sections` says professor 101 alone; `teaching` says 101 and 122. Two places hold one fact, and they disagree.

**(d)** Removed: `teaching` holds the line now. Removing a column is `ALTER`, which is Lesson 7's. Kept, it is a copy
that can disagree with `teaching`, the trouble Lesson 5 studies. The new line is `PROFESSOR }o..o{ SECTION : teaches`.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: A course with two prerequisites

The line `COURSE }o..o| COURSE : requires` gives a course at most one prerequisite, and the files hold it in one
column, `prereq_code` of `courses_file`. The university now wants Linear Algebra (MATH3101) to require Programming I
too.

**(a)** Write `prerequisites(course_code, prereq_code)`, both columns `VARCHAR`, with its keys: a course may now have
several prerequisites, and both columns point to `courses`. Then fill it from `courses_file`, with the rows that have a
`prereq_code`: the cell gives that statement. How many rows does it hold?

**(b)** Look up MATH3101, MATH9101 and COMP1101 in `courses_file`. Then write your prediction for each of the four
statements, and try them.

**(c)** Run the given statement, which keeps MATH3101's second prerequisite. Then find the course with the most
prerequisites, ties broken by `course_code`.

**(d)** Which statement of (b) breaks a rule that no key holds?

**Hint:** `prereq_code` points to `courses`, so its foreign key names the column `course_code` of `courses`.

```python
# %%sql
# -- TODO: your CREATE TABLE prerequisites here, then uncomment the lines
# INSERT INTO prerequisites
# SELECT course_code, prereq_code FROM courses_file WHERE prereq_code IS NOT NULL;
# SELECT COUNT(*) AS n FROM prerequisites
```

```python
# TODO: your query for (b), in a %%sql cell
```

```python
# show_error("INSERT INTO prerequisites VALUES ('MATH3101', 'COMP1101')")
# show_error("INSERT INTO prerequisites VALUES ('MATH3101', 'MATH2101')")
# show_error("INSERT INTO prerequisites VALUES ('MATH3101', 'MATH9101')")
# show_error("INSERT INTO prerequisites VALUES ('MATH3101', 'MATH3101')")
```

```python
# %%sql
# INSERT INTO prerequisites VALUES ('MATH3101', 'COMP1101')
```

```python
# TODO: your query for (c)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
CREATE TABLE prerequisites (
    course_code VARCHAR,
    prereq_code VARCHAR,
    PRIMARY KEY (course_code, prereq_code),
    FOREIGN KEY (course_code) REFERENCES courses (course_code),
    FOREIGN KEY (prereq_code) REFERENCES courses (course_code)
);
INSERT INTO prerequisites
SELECT course_code, prereq_code FROM courses_file WHERE prereq_code IS NOT NULL;
SELECT COUNT(*) AS n FROM prerequisites
~~~

~~~text
+----+
| n  |
+----+
| 18 |
+----+
~~~

18 rows: one for each course of the file that has a prerequisite.

**(b)**

~~~python
%%sql
SELECT course_code, title, prereq_code
FROM courses_file
WHERE course_code = 'MATH3101' OR course_code = 'MATH9101' OR course_code = 'COMP1101'
ORDER BY course_code
~~~

~~~text
+-------------+----------------+-------------+
| course_code |     title      | prereq_code |
+-------------+----------------+-------------+
|   COMP1101  | Programming I  |     None    |
|   MATH3101  | Linear Algebra |   MATH2101  |
+-------------+----------------+-------------+
~~~

MATH3101 requires MATH2101, COMP1101 is Programming I, and MATH9101 has no row: there is no such course.

~~~python
show_error("INSERT INTO prerequisites VALUES ('MATH3101', 'COMP1101')")
show_error("INSERT INTO prerequisites VALUES ('MATH3101', 'MATH2101')")
show_error("INSERT INTO prerequisites VALUES ('MATH3101', 'MATH9101')")
show_error("INSERT INTO prerequisites VALUES ('MATH3101', 'MATH3101')")
~~~

~~~text
accepted
Constraint Error: Duplicate key "course_code: MATH3101, prereq_code: MATH2101"
violates primary key constraint.
Constraint Error: Violates foreign key constraint because key "course_code:
MATH9101" does not exist in the referenced table
accepted
~~~

- Accepted: a new pair.
- Refused: the pair (MATH3101, MATH2101) is there already.
- Refused: there is no course MATH9101. The message names `course_code`, the column the foreign key points to.
- Accepted: each value is a course, and the pair is new. No key looks at both columns of one row.

**(c)**

~~~python
%%sql
INSERT INTO prerequisites VALUES ('MATH3101', 'COMP1101')
~~~

~~~text
+-------+
| Count |
+-------+
|   1   |
+-------+
~~~

~~~python
%%sql
SELECT course_code, COUNT(*) AS n
FROM prerequisites
GROUP BY course_code
ORDER BY n DESC, course_code
LIMIT 1
~~~

~~~text
+-------------+---+
| course_code | n |
+-------------+---+
|   MATH3101  | 2 |
+-------------+---+
~~~

MATH3101 now has 2 prerequisites, the only course with more than one.

**(d)** The last: a course that requires itself. Each column alone is a course, and the pair is new, so the keys
accept it; refusing it is a rule of Lesson 7. With `prereq_code` a column of `courses`, a course holds one
prerequisite; the junction table holds any number.
</details>
<!-- #endregion -->

### Exercise 2: Who chairs a department

The line `PROFESSOR |o..o| DEPARTMENT : chairs` is 1:1: a department has at most one chair, and a professor chairs at
most one department. No file holds it.

**(a)** Write `chairs(dept_id, emp_id)`, both columns `INTEGER`, keyed by `dept_id`, each column a foreign key to its
table. Fill it with the five given rows; History, department 60, has no chair yet.

**(b)** Look up department 80 and professor 130. Then write your prediction for each of the four statements, and try
them.

**(c)** Which marks of the line do these keys hold?

**(d)** Write `chairs_by_prof`, the same columns keyed by `emp_id` instead, fill it with the same rows, and try (b)'s
four statements on it. Which results change, and which maximum does this key hold?

```python
# %%sql
# -- TODO: your CREATE TABLE chairs here, then uncomment the lines
# INSERT INTO chairs VALUES (10, 101), (20, 102), (30, 103), (40, 104), (50, 105);
# SELECT dept_id, emp_id FROM chairs ORDER BY dept_id
```

```python
# TODO: your queries for (b), each in a %%sql cell
```

```python
# show_error("INSERT INTO chairs VALUES (10, 106)")
# show_error("INSERT INTO chairs VALUES (60, 101)")
# show_error("INSERT INTO chairs VALUES (60, 130)")
# show_error("INSERT INTO chairs VALUES (80, 101)")
```

```python
# %%sql
# -- TODO: your CREATE TABLE chairs_by_prof here, then uncomment the lines
# INSERT INTO chairs_by_prof VALUES (10, 101), (20, 102), (30, 103), (40, 104), (50, 105);
# SELECT COUNT(*) AS n FROM chairs_by_prof
```

```python
# TODO: (b)'s four statements on chairs_by_prof
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** `chairs(dept_id PK FK -> departments, emp_id FK -> professors)`:

~~~python
%%sql
CREATE TABLE chairs (
    dept_id INTEGER PRIMARY KEY,
    emp_id  INTEGER,
    FOREIGN KEY (dept_id) REFERENCES departments (dept_id),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
INSERT INTO chairs VALUES (10, 101), (20, 102), (30, 103), (40, 104), (50, 105);
SELECT dept_id, emp_id FROM chairs ORDER BY dept_id
~~~

~~~text
+---------+--------+
| dept_id | emp_id |
+---------+--------+
|    10   |  101   |
|    20   |  102   |
|    30   |  103   |
|    40   |  104   |
|    50   |  105   |
+---------+--------+
~~~

**(b)**

~~~python
%%sql
SELECT dept_id, name
FROM departments
ORDER BY dept_id
~~~

~~~text
+---------+------------------+
| dept_id |       name       |
+---------+------------------+
|    10   | Computer Science |
|    20   |   Mathematics    |
|    30   |     Biology      |
|    40   |    Chemistry     |
|    50   |     Physics      |
|    60   |     History      |
+---------+------------------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM professors
WHERE emp_id = 130
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

There is no department 80 and no professor 130.

~~~python
show_error("INSERT INTO chairs VALUES (10, 106)")
show_error("INSERT INTO chairs VALUES (60, 101)")
show_error("INSERT INTO chairs VALUES (60, 130)")
show_error("INSERT INTO chairs VALUES (80, 101)")
~~~

~~~text
Constraint Error: Duplicate key "dept_id: 10" violates primary key constraint.
accepted
Constraint Error: Violates foreign key constraint because key "emp_id: 130" does not
exist in the referenced table
Constraint Error: Violates foreign key constraint because key "dept_id: 80" does not
exist in the referenced table
~~~

- Refused: department 10 has a chair already.
- Accepted: History gets a chair, and professor 101 now chairs two departments.
- Refused: there is no professor 130.
- Refused: there is no department 80.

**(c)** Beside PROFESSOR, `|o`: a department has at most one chair. Held, by the primary key on `dept_id`. Beside
DEPARTMENT, `o|`: a professor chairs at most one department. Not held: professor 101 was accepted for a second
department; holding it needs a rule of Lesson 7. The two `o`s, a department with no chair and a professor who chairs
none, give a key nothing to hold.

**(d)**

~~~python
%%sql
CREATE TABLE chairs_by_prof (
    dept_id INTEGER,
    emp_id  INTEGER PRIMARY KEY,
    FOREIGN KEY (dept_id) REFERENCES departments (dept_id),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
INSERT INTO chairs_by_prof VALUES (10, 101), (20, 102), (30, 103), (40, 104), (50, 105);
SELECT COUNT(*) AS n FROM chairs_by_prof
~~~

~~~text
+---+
| n |
+---+
| 5 |
+---+
~~~

~~~python
show_error("INSERT INTO chairs_by_prof VALUES (10, 106)")
show_error("INSERT INTO chairs_by_prof VALUES (60, 101)")
show_error("INSERT INTO chairs_by_prof VALUES (60, 130)")
show_error("INSERT INTO chairs_by_prof VALUES (80, 101)")
~~~

~~~text
accepted
Constraint Error: Duplicate key "emp_id: 101" violates primary key constraint.
Constraint Error: Violates foreign key constraint because key "emp_id: 130" does not
exist in the referenced table
Constraint Error: Duplicate key "emp_id: 101" violates primary key constraint.
~~~

The first two change. Department 10 takes a second chair, professor 106, and professor 101 is refused a second
department. The last two are still refused; the fourth now for two reasons, and the message names the repeated
`emp_id`. This key holds the maximum beside DEPARTMENT, one department for a professor, and loses the one beside
PROFESSOR. Each table holds one of the two maxima with its primary key, and neither holds both.
</details>
<!-- #endregion -->

### Exercise 3: A code that changes

The university wants COMP3201 to be called DATA3201, and its title to be Database Systems. An `UPDATE`
changes rows in place: `SET c = v` writes `v` in the column `c` of each row that passes its `WHERE`.

**(a)** Predict, then try both statements.

**(b)** Which tables point to `courses`? How many rows of each have COMP3201? In `prerequisites`, the table of
Exercise 1, look in both columns: the rows where COMP3201 is in `course_code` or in `prereq_code`.

**(c)** Are `email` and the department's `name` surrogate keys or natural ones? How many students have no e-mail, and
could `email` be the primary key of `students`? Why do professors point to `dept_id`, not to the department's name?

**(d)** Suppose `courses` had a surrogate key, `course_id`, with `course_code` an ordinary column. What would the
renaming change?

```python
# show_error("UPDATE courses SET course_code = 'DATA3201' WHERE course_code = 'COMP3201'")
# show_error("UPDATE courses SET title = 'Database Systems' WHERE course_code = 'COMP3201'")
```

```python
# TODO: your queries for (b), each in a %%sql cell
```

```python
# TODO: your query for (c)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
show_error("UPDATE courses SET course_code = 'DATA3201' WHERE course_code = 'COMP3201'")
show_error("UPDATE courses SET title = 'Database Systems' WHERE course_code = 'COMP3201'")
~~~

~~~text
Constraint Error: Violates foreign key constraint because key "course_code:
COMP3201" is still referenced by a foreign key in a different table. If this is an
unexpected constraint violation, please refer to our foreign key limitations in the
documentation
accepted
~~~

The code is refused: rows point to it, and a foreign key must not lose the row it points to. The title is accepted:
nothing points to a title.

**(b)** `sections` and `prerequisites` point to `courses`.

~~~python
%%sql
SELECT COUNT(*) AS n
FROM sections
WHERE course_code = 'COMP3201'
~~~

~~~text
+---+
| n |
+---+
| 5 |
+---+
~~~

~~~python
%%sql
SELECT course_code, prereq_code
FROM prerequisites
WHERE course_code = 'COMP3201' OR prereq_code = 'COMP3201'
ORDER BY course_code, prereq_code
~~~

~~~text
+-------------+-------------+
| course_code | prereq_code |
+-------------+-------------+
|   COMP3201  |   COMP2101  |
+-------------+-------------+
~~~

5 sections and 1 row of `prerequisites`, where COMP3201 requires COMP2101. Each would have to change with the code.

**(c)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM students
WHERE email IS NULL
~~~

~~~text
+---+
| n |
+---+
| 9 |
+---+
~~~

Both are natural: their values mean something outside the database. 9 students have no e-mail, so `email` cannot be
the primary key: a primary key's value is always known, and a primary key refuses `NULL`. An e-mail can also change.
A department can be renamed, and its number stays: the professors that point to `dept_id` need no change.

**(d)** One value in one row: the rows that point to the course would hold its `course_id`, which does not change.
</details>
<!-- #endregion -->

## Summary

- The logical design turns each box and line of a diagram into tables and keys. A strong entity type becomes a table,
  its key the primary key; a composite attribute a column for each part, when the parts are used apart (here `name`
  is kept whole); a derived attribute no column.
- A multivalued attribute becomes a table keyed by the owner's key with the value:
  `student_phones(student_id PK FK -> students, phone_number PK, phone_type)`.
- A 1:N line becomes a foreign key in the table of the many side (`professors.dept_id`, `sections.emp_id`); a M:N
  line a junction table keyed by its two foreign keys (`teaching`, `prerequisites`); a 1:1 line one foreign key on a
  side chosen, or a table of its own keyed by one side (`chairs`).
- The keys refuse a value that points to no row (department 99, professor 130) and a repeated key (a second row for
  section 74). They accept what no key looks at: a professor with no department, a course that requires itself, a
  professor who chairs two departments. Those need a rule of Lesson 7.
- A primary key should be always known and should not change: `course_code`, a natural key that rows point to,
  cannot be renamed in place.
- Lesson 5 studies what goes wrong when a fact is kept in two places, as `sections.emp_id` and `teaching` were in
  Step 3.
